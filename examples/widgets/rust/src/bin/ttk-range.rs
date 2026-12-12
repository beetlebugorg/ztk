// The ttk-range example of docs/widgets/ttk.md in Rust: a combobox, a
// spinbox, a scale, and two progress bars, one on the variable of the
// scale.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Export video")?;
    let f = ztk.ttk_frame(&root, TtkFrameOptions { padding: Some("16".into()), ..Default::default() })?;
    // The scale and the bar Level share the variable.
    let level = ztk.variable(String::from("60"))?;
    let quality = ztk.combobox(&f.w, ComboboxOptions { values: Some("720p 1080p 4K".into()), state: Some("readonly".into()),
        width: Some(8), ..Default::default() })?;
    quality.w.combobox_set_current("1")?;
    let q = quality.w.clone();
    quality.w.bind("<<ComboboxSelected>>", Box::new(move |_, _| {
        if let Ok(text) = q.entry_get() {
            println!("quality: {}", text);
        }
    }))?;
    let copies = ztk.ttk_spinbox(&f.w, TtkSpinboxOptions { from: Some(1.0), to: Some(10.0), width: Some(4), ..Default::default() })?;
    copies.w.entry_set_text("1")?;
    let volume = ztk.ttk_scale(&f.w, TtkScaleOptions { from: Some(0.0), to: Some(100.0), variable: Some(level.clone()), ..Default::default() })?;
    let bar = ztk.progressbar(&f.w, ProgressbarOptions { maximum: Some(100.0), variable: Some(level.clone()), ..Default::default() })?;
    let busy = ztk.progressbar(&f.w, ProgressbarOptions { mode: Some("indeterminate".into()), ..Default::default() })?;
    let rows = [("Quality", &quality.w, "w"), ("Copies", &copies.w, "w"), ("Volume", &volume.w, "ew"), ("Level", &bar.w, "ew"),
        ("Upload", &busy.w, "ew")];
    for (i, (label, field, sticky)) in rows.iter().enumerate() {
        let row = i as i32;
        let l = ztk.ttk_label(&f.w, TtkLabelOptions { text: Some(label.to_string()), ..Default::default() })?;
        l.w.grid(Grid { row: Some(row), column: Some(0), sticky: Some("w".into()), padx: Some(0), padx_right: Some(12), pady: Some(4),
            ..Default::default() })?;
        field.grid(Grid { row: Some(row), column: Some(1), sticky: Some(sticky.to_string()), pady: Some(4), ..Default::default() })?;
    }
    f.w.grid_set_column(1, GridLine { weight: Some(1), ..Default::default() })?;
    f.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() })?;
    let b = busy.w.clone();
    ztk.after(500, Box::new(move |_| { let _ = b.progressbar_start(50); }))?;
    ztk.run();
    Ok(())
}
