// The game-jumper example of docs/game-loop.md in Rust: a ball that jumps
// on a key or a tap, with the best count of jumps in a save.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use std::cell::RefCell;
use std::rc::Rc;
use ztk::*;

// The step of the game in seconds: the loop runs 60 steps in each second.
const DT: f64 = 1.0 / 60.0;

// The value of a key of a dict with no spaces in its values.
fn field(dict: &str, key: &str) -> String {
    let f: Vec<&str> = dict.split_whitespace().collect();
    f.chunks(2).find(|p| p.len() == 2 && p[0] == key).map(|p| p[1].to_string()).unwrap_or_default()
}

// The top left corner of the ball, its speed, and the counts.
struct State {
    x: f64,
    y: f64,
    vy: f64,
    jumps: i64,
    best: i64,
}

fn main() -> Result<()> {
    // The commands call the game of the app, so they share it.
    let ztk = Rc::new(Ztk::new(Options::default())?);
    let root = ztk.root();
    let canvas = ztk.canvas(&root, CanvasOptions { width: Some(320), height: Some(180), background: Some("#101820".into()),
        highlightthickness: Some(0), ..Default::default() })?;
    canvas.w.pack(Pack::default())?;
    let c = canvas.w.clone();
    c.canvas_create_item("rectangle", "0 170 320 180", CanvasItem { fill: Some("#3b4456".into()), width: Some(0), ..Default::default() })?;
    c.canvas_create_item("oval", "150 60 170 80", CanvasItem { fill: Some("#ffe27a".into()), width: Some(0), tags: Some("ball".into()),
        ..Default::default() })?;
    c.canvas_create_item("text", "8 8", CanvasItem { fill: Some("white".into()), tags: Some("score".into()), ..Default::default() })?;
    c.canvas_set_item("score", "-anchor", "nw")?;
    c.canvas_create_item("text", "312 8", CanvasItem { fill: Some("#8a93a6".into()), tags: Some("frames".into()), ..Default::default() })?;
    c.canvas_set_item("frames", "-anchor", "ne")?;
    ztk.game_action("jump", ActionSources { keys: Some("space Up".into()), touch: Some("tap".into()), ..Default::default() })?;
    root.game_view(GameView { fit: Some("letterbox".into()), ..Default::default() })?;
    let best = field(&ztk.game_load("jumper", "best 0")?, "best").parse().unwrap_or(0);
    let s = Rc::new(RefCell::new(State { x: 150.0, y: 60.0, vy: 0.0, jumps: 0, best }));
    let (app, cs) = (ztk.clone(), c.clone());
    ztk.game_loop(Box::new(move |_| {
        let mut s = s.borrow_mut();
        if app.game_pressed("jump").unwrap_or(false) {
            s.vy = -260.0;
            s.jumps += 1;
        }
        s.vy += 700.0 * DT;
        s.x += 40.0 * DT;
        s.y += s.vy * DT;
        if s.y + 20.0 > 170.0 {
            s.y = 150.0;
            s.vy = 0.0;
        }
        if s.x > 320.0 {
            s.x -= 340.0;
            if s.jumps > s.best {
                s.best = s.jumps;
                let _ = app.game_save("jumper", &format!("best {}", s.best));
            }
            s.jumps = 0;
        }
        let _ = cs.canvas_coords("ball", &format!("{} {} {} {}", s.x, s.y, s.x + 20.0, s.y + 20.0));
        let _ = cs.canvas_set_item("score", "-text", &format!("jumps {}  best {}", s.jumps, s.best));
    }), LoopOptions { rate: Some(60), ..Default::default() })?;
    let (app, cd) = (ztk.clone(), c.clone());
    ztk.game_draw(Box::new(move |_| {
        if let Ok(info) = app.game_info() {
            let _ = cd.canvas_set_item("frames", "-text", &format!("frame {}", field(&info, "frames")));
        }
    }))?;
    ztk.run();
    Ok(())
}
