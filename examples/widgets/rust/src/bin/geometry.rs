// The geometry example of docs/widgets/geometry.md in Rust: pack, grid,
// and place in one window.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Contact")?;
    ztk.style_add("Label.badge { background: var(--accent); color: var(--accent-fg); border-radius: 9px; padding: 1px 8px; font-size: 11px; }")?;

    // pack: a toolbar at the top, a status line at the bottom.
    let bar = ztk.frame(&root, FrameOptions::default())?;
    for text in ["New", "Open"] {
        let b = ztk.button(&bar.w, ButtonOptions { text: Some(text.into()), ..Default::default() })?;
        b.w.pack(Pack { side: Some(Side::Left), padx: Some(0), padx_right: Some(8), ..Default::default() })?;
    }
    bar.w.pack(Pack { side: Some(Side::Top), fill: Some(Fill::X), padx: Some(16), pady: Some(16), pady_bottom: Some(8), ..Default::default() })?;
    let status = ztk.label(&root, LabelOptions { text: Some("Ready".into()), anchor: Some(Anchor::W), ..Default::default() })?;
    status.w.pack(Pack { side: Some(Side::Bottom), fill: Some(Fill::X), padx: Some(16), pady: Some(8), ..Default::default() })?;

    // grid: a form with a column that grows.
    let form = ztk.frame(&root, FrameOptions::default())?;
    for (row, text) in ["Name", "Email"].iter().enumerate() {
        let l = ztk.label(&form.w, LabelOptions { text: Some(text.to_string()), ..Default::default() })?;
        let e = ztk.entry(&form.w, EntryOptions::default())?;
        let row = row as i32;
        l.w.grid(Grid { row: Some(row), column: Some(0), sticky: Some("e".into()), padx: Some(4), pady: Some(4), ..Default::default() })?;
        e.w.grid(Grid { row: Some(row), column: Some(1), sticky: Some("ew".into()), padx: Some(4), pady: Some(4), ..Default::default() })?;
    }
    form.w.grid_set_column(1, GridLine { weight: Some(1), ..Default::default() })?;
    form.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), padx: Some(12), ..Default::default() })?;

    // place: a badge in the corner of the form.
    let badge = ztk.label(&root, LabelOptions { text: Some("New".into()), ..Default::default() })?;
    badge.w.class_add("badge")?;
    badge.w.place(Place { in_: Some(form.w.clone()), relx: Some(1.0), x: Some(4), y: Some(-6), anchor: Some(Anchor::Ne), ..Default::default() })?;
    ztk.run();
    Ok(())
}
