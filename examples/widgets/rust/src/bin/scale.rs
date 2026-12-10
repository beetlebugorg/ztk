// The scale example of docs/widgets/range.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Sound")?;
    Toplevel { w: root.clone() }.set(ToplevelOptions { padx: Some(16), pady: Some(16), ..Default::default() })?;
    let vol = ztk.variable(40.0_f64)?;
    let shown = ztk.variable(String::from("40"))?;
    let (v2, s2) = (vol.clone(), shown.clone());
    vol.watch(Box::new(move |_| {
        let _ = s2.set((v2.get().unwrap_or(0.0) as i64).to_string());
    }))?;
    let mute = ztk.variable(false)?;
    let l = ztk.label(&root, LabelOptions { text: Some("Volume".into()), ..Default::default() })?;
    let v = ztk.label(&root, LabelOptions { textvariable: Some(shown), ..Default::default() })?;
    let s = ztk.scale(&root, ScaleOptions { orient: Some(Orient::Horizontal), from: Some(0.0), to: Some(100.0),
        variable: Some(vol), tickinterval: Some(25.0), showvalue: Some(false), ..Default::default() })?;
    let (s2, m2) = (s.clone(), mute.clone());
    let m = ztk.checkbutton(&root, CheckbuttonOptions { text: Some("Mute".into()), variable: Some(mute),
        command: Some(Box::new(move |_| {
            let state = if m2.get().unwrap_or(false) { State::Disabled } else { State::Normal };
            let _ = s2.set(ScaleOptions { state: Some(state), ..Default::default() });
        })), ..Default::default() })?;
    m.w.class_add("switch")?;
    l.w.grid(Grid { row: Some(0), column: Some(0), sticky: Some("w".into()), ..Default::default() })?;
    v.w.grid(Grid { row: Some(0), column: Some(1), sticky: Some("e".into()), ..Default::default() })?;
    s.w.grid(Grid { row: Some(1), column: Some(0), columnspan: Some(2), sticky: Some("ew".into()), pady: Some(8), ..Default::default() })?;
    m.w.grid(Grid { row: Some(2), column: Some(0), columnspan: Some(2), sticky: Some("w".into()), ..Default::default() })?;
    root.grid_set_column(0, GridLine { weight: Some(1), ..Default::default() })?;
    ztk.run();
    Ok(())
}
