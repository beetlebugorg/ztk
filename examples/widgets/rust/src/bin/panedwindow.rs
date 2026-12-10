// The panedwindow example of docs/widgets/panes.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Mail")?;
    let p = ztk.panedwindow(&root, PanedwindowOptions::default())?;
    let folders = ztk.listbox(&p.w, ListboxOptions { width: Some(8), activestyle: Some("none".into()), ..Default::default() })?;
    for f in ["Inbox", "Drafts", "Sent", "Archive"] {
        folders.w.text_insert("end", f)?;
    }
    folders.w.listbox_set_selection("0", "0")?;
    folders.w.class_add("sidebar")?;
    let right = ztk.ttk_panedwindow(&p.w, TtkPanedwindowOptions { orient: Some("vertical".into()), ..Default::default() })?;
    let list = ztk.listbox(&right.w, ListboxOptions { height: Some(3), ..Default::default() })?;
    for m in ["Lunch on Friday?", "Your invoice for November", "Build 412 passed"] {
        list.w.text_insert("end", m)?;
    }
    list.w.listbox_set_selection("0", "0")?;
    let body = ztk.message(&right.w, MessageOptions { width: Some(220),
        text: Some("Lunch on Friday at noon? Drag a sash to resize the panes.".into()), ..Default::default() })?;
    right.w.panedwindow_add(&list.w, PaneAdd { weight: Some(1), ..Default::default() })?;
    right.w.panedwindow_add(&body.w, PaneAdd { weight: Some(2), ..Default::default() })?;
    p.w.panedwindow_add(&folders.w, PaneAdd { stretch: Some(Stretch::Never), ..Default::default() })?;
    p.w.panedwindow_add(&right.w, PaneAdd { stretch: Some(Stretch::Always), ..Default::default() })?;
    p.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), padx: Some(8), pady: Some(8), ..Default::default() })?;
    ztk.run();
    Ok(())
}
