// The game-frames example of docs/game-loop.md in Rust: one ball moves in
// each step of the game, the other in each frame of the display.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use std::cell::Cell;
use std::rc::Rc;
use ztk::*;

// The step of the game in seconds: the loop runs 60 steps in each second.
const DT: f64 = 1.0 / 60.0;

// The value of a key of the dict of `game info`.
fn field(info: &str, key: &str) -> String {
    let f: Vec<&str> = info.split_whitespace().collect();
    f.chunks(2).find(|p| p.len() == 2 && p[0] == key).map(|p| p[1].to_string()).unwrap_or_default()
}

fn wrap(x: f64) -> f64 {
    if x > 320.0 { x - 336.0 } else { x }
}

fn place(c: &Widget, tag: &str, x: f64, y: f64) {
    let _ = c.canvas_coords(tag, &format!("{} {} {} {}", x, y, x + 16.0, y + 16.0));
}

fn main() -> Result<()> {
    // The commands call the game of the app, so they share it.
    let ztk = Rc::new(Ztk::new(Options::default())?);
    let root = ztk.root();
    let canvas = ztk.canvas(&root, CanvasOptions { width: Some(320), height: Some(120), background: Some("#101820".into()),
        highlightthickness: Some(0), ..Default::default() })?;
    canvas.w.pack(Pack::default())?;
    let c = canvas.w.clone();
    c.canvas_create_item("oval", "0 34 16 50", CanvasItem { fill: Some("#ffe27a".into()), width: Some(0), tags: Some("step".into()),
        ..Default::default() })?;
    c.canvas_create_item("oval", "0 76 16 92", CanvasItem { fill: Some("#7ad7ff".into()), width: Some(0), tags: Some("frame".into()),
        ..Default::default() })?;
    c.canvas_create_item("text", "8 8", CanvasItem { fill: Some("white".into()), tags: Some("hud".into()), ..Default::default() })?;
    c.canvas_set_item("hud", "-anchor", "nw")?;
    let bar = ztk.ttk_frame(&root, TtkFrameOptions { padding: Some("6".into()), ..Default::default() })?;
    bar.w.pack(Pack { fill: Some(Fill::X), ..Default::default() })?;
    let scale = ztk.variable(String::from("1"))?;
    for (value, text) in [("0", "Stop"), ("0.5", "Half"), ("1", "Normal"), ("2", "Twice")] {
        let (app, v) = (ztk.clone(), scale.clone());
        let speed: Command = Box::new(move |_| {
            if let Some(f) = v.get().ok().and_then(|s| s.parse::<f64>().ok()) {
                let _ = app.game_set_scale(f);
            }
        });
        let r = ztk.ttk_radiobutton(&bar.w, TtkRadiobuttonOptions { text: Some(text.into()), variable: Some(scale.clone()),
            value: Some(value.into()), command: Some(speed), ..Default::default() })?;
        r.w.pack(Pack { side: Some(Side::Left), padx: Some(4), ..Default::default() })?;
    }
    // The left edges of the two balls; the program keeps them.
    let (step_x, frame_x) = (Rc::new(Cell::new(0.0)), Rc::new(Cell::new(0.0)));
    let (cs, sx) = (c.clone(), step_x.clone());
    ztk.game_loop(Box::new(move |_| {
        sx.set(wrap(sx.get() + 60.0 * DT));
        place(&cs, "step", sx.get(), 34.0);
    }), LoopOptions { rate: Some(60), ..Default::default() })?;
    let (app, cd, fx) = (ztk.clone(), c.clone(), frame_x.clone());
    ztk.game_draw(Box::new(move |_| {
        fx.set(wrap(fx.get() + 1.0));
        place(&cd, "frame", fx.get(), 76.0);
        if let Ok(info) = app.game_info() {
            let _ = cd.canvas_set_item("hud", "-text", &format!("frame {}  step {}  dropped {}", field(&info, "frames"),
                field(&info, "time"), field(&info, "dropped")));
        }
    }))?;
    ztk.run();
    Ok(())
}
