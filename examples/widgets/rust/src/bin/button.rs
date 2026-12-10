// The button example of docs/widgets/basic.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Print queue")?;
    ztk.style_add("Label.muted { color: var(--muted); }")?;
    let file = ztk.label(&root, LabelOptions { text: Some("bracket-v2.gcode".into()),
        font: Some("TkDefaultFont 13 bold".into()), ..Default::default() })?;
    let info = ztk.label(&root, LabelOptions { text: Some("Ready · 42 minutes · PLA".into()), ..Default::default() })?;
    info.w.class_add("muted")?;
    let bar = ztk.frame(&root, FrameOptions::default())?;
    let start = ztk.button(&bar.w, ButtonOptions { text: Some("Start print".into()), ..Default::default() })?;
    let stop = ztk.button(&bar.w, ButtonOptions { text: Some("Stop".into()), state: Some(State::Disabled), ..Default::default() })?;
    // The command of each button sets the state of both buttons.
    let swap = |on: &Button, off: &Button, text: &'static str| -> Command {
        let (on, off, info) = (on.clone(), off.clone(), info.clone());
        Box::new(move |_| {
            let _ = off.set(ButtonOptions { state: Some(State::Disabled), ..Default::default() });
            let _ = on.set(ButtonOptions { state: Some(State::Normal), ..Default::default() });
            let _ = info.set(LabelOptions { text: Some(text.into()), ..Default::default() });
        })
    };
    start.set(ButtonOptions { command: Some(swap(&stop, &start, "Printing layer 1 of 180")), ..Default::default() })?;
    stop.set(ButtonOptions { command: Some(swap(&start, &stop, "Stopped · the bed cools down")), ..Default::default() })?;
    start.w.class_add("primary")?;
    file.w.pack(Pack { anchor: Some(Anchor::W), padx: Some(16), pady: Some(16), pady_bottom: Some(0), ..Default::default() })?;
    info.w.pack(Pack { anchor: Some(Anchor::W), padx: Some(16), ..Default::default() })?;
    bar.w.pack(Pack { anchor: Some(Anchor::W), padx: Some(12), pady: Some(12), ..Default::default() })?;
    start.w.pack(Pack { side: Some(Side::Left), padx: Some(4), ..Default::default() })?;
    stop.w.pack(Pack { side: Some(Side::Left), padx: Some(4), ..Default::default() })?;
    ztk.run();
    Ok(())
}
