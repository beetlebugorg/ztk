// The scrollbar example of docs/widgets/range.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Share")?;
    Toplevel { w: root.clone() }.set(ToplevelOptions { padx: Some(16), pady: Some(16), ..Default::default() })?;
    let l = ztk.label(&root, LabelOptions { text: Some("Anyone with the link can view the file.".into()), ..Default::default() })?;
    let link = ztk.entry(&root, EntryOptions::default())?;
    let lv = link.w.clone();
    let sb = ztk.scrollbar(&root, ScrollbarOptions { orient: Some("horizontal".into()), command: Some(Box::new(move |_, v: &View| {
        let _ = match v.action {
            ViewAction::Moveto => lv.entry_xview_moveto(v.fraction),
            ViewAction::Scroll => lv.entry_xview_scroll(v.number, v.what),
        };
    })), ..Default::default() })?;
    let sv = sb.w.clone();
    link.set(EntryOptions { xscrollcommand: Some(Box::new(move |_, first, last| {
        let _ = sv.scrollbar_set_view(first, last);
    })), ..Default::default() })?;
    link.w.entry_insert("0", "https://files.example.com/s/7f3a9c2e/quarterly-report-final-v3.pdf?view=1")?;
    link.w.entry_xview_moveto(0.0)?;
    let copy = ztk.button(&root, ButtonOptions { text: Some("Copy link".into()), ..Default::default() })?;
    // Copy link puts the link on the clipboard.
    let (lw, c) = (link.w.clone(), copy.clone());
    copy.set(ButtonOptions { command: Some(Box::new(move |_| {
        let text = lw.entry_get().unwrap_or_default();
        let _ = c.w.clipboard_clear();
        let _ = c.w.clipboard_append(&text);
        let _ = c.set(ButtonOptions { text: Some("Copied".into()), ..Default::default() });
    })), ..Default::default() })?;
    copy.w.class_add("primary")?;
    l.w.pack(Pack { anchor: Some(Anchor::W), ..Default::default() })?;
    let row = || Pack { fill: Some(Fill::X), pady: Some(8), pady_bottom: Some(0), ..Default::default() };
    link.w.pack(row())?;
    sb.w.pack(row())?;
    copy.w.pack(Pack { anchor: Some(Anchor::E), pady: Some(8), ..Default::default() })?;
    ztk.run();
    Ok(())
}
