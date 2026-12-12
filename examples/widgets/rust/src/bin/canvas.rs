// The canvas example of docs/widgets/canvas.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use std::cell::RefCell;
use std::rc::Rc;
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Sprint board")?;
    let canvas = ztk.canvas(&root, CanvasOptions { highlightthickness: Some(0), ..Default::default() })?;
    canvas.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() })?;
    let c = canvas.w.clone();
    let notes = [("Fix the login bug", "#fde68a"), ("Write the release notes", "#bfdbfe"), ("Ship 1.2", "#bbf7d0")];
    let mut x = 16;
    for (i, (text, color)) in notes.iter().enumerate() {
        let tags = format!("note note{}", i + 1);
        c.canvas_create_item("rectangle", &format!("{} 48 {} 128", x, x + 100), CanvasItem { fill: Some(color.to_string()),
            outline: Some(String::new()), tags: Some(tags.clone()), ..Default::default() })?;
        let id = c.canvas_create_item("text", &format!("{} 58", x + 10), CanvasItem { text: Some(text.to_string()),
            fill: Some("#1f2937".into()), tags: Some(tags), ..Default::default() })?;
        c.canvas_set_item(&id, "-width", "80")?;
        c.canvas_set_item(&id, "-anchor", "nw")?;
        x += 112;
    }
    let hint = c.canvas_create_item("text", "16 24", CanvasItem { text: Some("Drag a note".into()), ..Default::default() })?;
    c.canvas_set_item(&hint, "-anchor", "w")?;
    // The tag of the note under the pointer, such as "note2", and the
    // last place of the pointer.
    let state = Rc::new(RefCell::new((String::new(), 0, 0)));
    {
        let (c2, state) = (c.clone(), state.clone());
        c.canvas_bind("note", "<Button-1>", Box::new(move |_, e| {
            let mut s = state.borrow_mut();
            s.1 = e.x;
            s.2 = e.y;
            // The tags of an item are "note", its own tag, and "current".
            if let Some(tag) = c2.canvas_gettags("current").ok().and_then(|t| t.split_whitespace().nth(1).map(String::from)) {
                let _ = c2.canvas_raise(&tag);
                s.0 = tag;
            }
        }))?;
    }
    {
        let (c2, state) = (c.clone(), state.clone());
        c.canvas_bind("note", "<B1-Motion>", Box::new(move |_, e| {
            let mut s = state.borrow_mut();
            let _ = c2.canvas_move(&s.0, e.x - s.1, e.y - s.2);
            s.1 = e.x;
            s.2 = e.y;
        }))?;
    }
    ztk.run();
    Ok(())
}
