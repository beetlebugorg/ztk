// The ttk example of docs/widgets/ttk.md in Rust: ttk buttons, an entry,
// and a labelframe, with a style for the main action.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Sync settings")?;
    ztk.ttk_style_set("Accent.TButton", "-foreground", "white")?;
    ztk.ttk_style_set("Accent.TButton", "-background", "#2563eb")?;
    ztk.ttk_style_set_map("Accent.TButton", "-background", "active #1d4ed8")?;
    let notify = ztk.variable(String::from("0"))?;
    let wifi = ztk.variable(String::from("1"))?;
    let every = ztk.variable(String::from("day"))?;
    let f = ztk.ttk_frame(&root, TtkFrameOptions { padding: Some("16".into()), ..Default::default() })?;
    let lf = ztk.ttk_labelframe(&f.w, TtkLabelframeOptions { text: Some("Account".into()), padding: Some("12".into()), ..Default::default() })?;
    let name = ztk.ttk_entry(&lf.w, TtkEntryOptions { width: Some(24), ..Default::default() })?;
    let n = ztk.ttk_checkbutton(&lf.w, TtkCheckbuttonOptions { text: Some("Email me".into()), variable: Some(notify), ..Default::default() })?;
    let w = ztk.ttk_checkbutton(&lf.w, TtkCheckbuttonOptions { text: Some("Wi-Fi only".into()), style: Some("Switch.TCheckbutton".into()),
        variable: Some(wifi), ..Default::default() })?;
    let s = ztk.ttk_radiobutton(&lf.w, TtkRadiobuttonOptions { text: Some("Hourly".into()), variable: Some(every.clone()),
        value: Some("hour".into()), ..Default::default() })?;
    let m = ztk.ttk_radiobutton(&lf.w, TtkRadiobuttonOptions { text: Some("Daily".into()), variable: Some(every),
        value: Some("day".into()), ..Default::default() })?;
    let sep = ztk.separator(&lf.w, SeparatorOptions { orient: Some("horizontal".into()), ..Default::default() })?;
    let status = ztk.ttk_label(&f.w, TtkLabelOptions { text: Some("Ready".into()), ..Default::default() })?;
    let (entry, label) = (name.w.clone(), status.clone());
    let apply: Command = Box::new(move |_| {
        if let Ok(who) = entry.entry_get() {
            let _ = label.set(TtkLabelOptions { text: Some(format!("Saved for {}", who)), ..Default::default() });
        }
    });
    let ok = ztk.ttk_button(&lf.w, TtkButtonOptions { text: Some("Apply".into()), style: Some("Accent.TButton".into()),
        command: Some(apply), ..Default::default() })?;
    let grip = ztk.sizegrip(&f.w, SizegripOptions::default())?;
    name.w.entry_insert("0", "ada@example.com")?;
    name.w.grid(Grid { row: Some(0), column: Some(0), columnspan: Some(3), sticky: Some("ew".into()), pady: Some(0), pady_bottom: Some(8),
        ..Default::default() })?;
    for (i, b) in [&n.w, &w.w, &s.w, &m.w].iter().enumerate() {
        let i = i as i32;
        b.grid(Grid { row: Some(1 + i / 2), column: Some(i % 2), sticky: Some("w".into()), padx: Some(0), padx_right: Some(12),
            ..Default::default() })?;
    }
    sep.w.grid(Grid { row: Some(3), column: Some(0), columnspan: Some(3), sticky: Some("ew".into()), pady: Some(8), ..Default::default() })?;
    ok.w.grid(Grid { row: Some(4), column: Some(0), sticky: Some("w".into()), ..Default::default() })?;
    f.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() })?;
    lf.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() })?;
    status.w.pack(Pack { side: Some(Side::Left), pady: Some(8), pady_bottom: Some(0), ..Default::default() })?;
    grip.w.pack(Pack { side: Some(Side::Right), anchor: Some(Anchor::Se), ..Default::default() })?;
    ztk.run();
    Ok(())
}
