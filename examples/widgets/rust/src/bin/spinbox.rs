// The spinbox example of docs/widgets/entry.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn cell(row: i32, column: i32, sticky: &str, pady: i32) -> Grid {
    Grid { row: Some(row), column: Some(column), sticky: Some(sticky.into()), padx: Some(8), pady: Some(pady), ..Default::default() }
}

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Print")?;
    ztk.style_add("Label.muted { color: var(--muted); }")?;
    Toplevel { w: root.clone() }.set(ToplevelOptions { padx: Some(16), pady: Some(16), ..Default::default() })?;
    let lc = ztk.label(&root, LabelOptions { text: Some("Copies".into()), ..Default::default() })?;
    let copies = ztk.spinbox(&root, SpinboxOptions { from: Some(1.0), to: Some(99.0), width: Some(6), ..Default::default() })?;
    let ls = ztk.label(&root, LabelOptions { text: Some("Paper".into()), ..Default::default() })?;
    let paper = ztk.spinbox(&root, SpinboxOptions { values: Some("A4 A5 Letter Legal".into()),
        state: Some(EntryState::Readonly), width: Some(8), ..Default::default() })?;
    let status = ztk.label(&root, LabelOptions::default())?;
    status.w.class_add("muted")?;
    let (c2, p2, s2) = (copies.clone(), paper.clone(), status.clone());
    let print = ztk.button(&root, ButtonOptions { text: Some("Print".into()), command: Some(Box::new(move |_| {
        let text = format!("{} × {} sent to the printer", c2.w.entry_get().unwrap_or_default(), p2.w.entry_get().unwrap_or_default());
        let _ = s2.set(LabelOptions { text: Some(text), ..Default::default() });
    })), ..Default::default() })?;
    print.w.class_add("primary")?;
    lc.w.grid(cell(0, 0, "e", 4))?;
    copies.w.grid(cell(0, 1, "w", 4))?;
    ls.w.grid(cell(1, 0, "e", 4))?;
    paper.w.grid(cell(1, 1, "w", 4))?;
    print.w.grid(cell(2, 1, "w", 8))?;
    status.w.grid(cell(3, 1, "w", 0))?;
    ztk.run();
    Ok(())
}
