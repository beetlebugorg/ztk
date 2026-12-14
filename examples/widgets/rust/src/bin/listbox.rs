// The listbox example of docs/widgets/listbox.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

const MAIL: [&[&str]; 4] = [
    &["Lunch on Friday?", "Your invoice for November", "Build 412 passed"],
    &["Re: the new logo"],
    &[],
    &["Trip photos", "Tickets for Lisbon", "Welcome to the team"],
];

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Mail")?;
    let side = ztk.listbox(&root, ListboxOptions { width: Some(8), activestyle: Some("none".into()),
        exportselection: Some(false), ..Default::default() })?;
    for b in ["Inbox", "Drafts", "Sent", "Archive"] {
        side.w.listbox_insert("end", b)?;
    }
    side.w.class_add("sidebar")?;
    let list = ztk.listbox(&root, ListboxOptions { emptytext: Some("No messages".into()), ..Default::default() })?;
    let lv = list.w.clone();
    let sb = ztk.scrollbar(&root, ScrollbarOptions { command: Some(Box::new(move |_, v: &View| {
        let _ = match v.action {
            ViewAction::Moveto => lv.listbox_yview_moveto(v.fraction),
            ViewAction::Scroll => lv.listbox_yview_scroll(v.number, v.what),
        };
    })), ..Default::default() })?;
    let sv = sb.w.clone();
    list.set(ListboxOptions { yscrollcommand: Some(Box::new(move |_, first, last| {
        let _ = sv.scrollbar_set_view(first, last);
    })), ..Default::default() })?;
    // A new box in the side list shows its mail.
    let (sw, lw) = (side.w.clone(), list.w.clone());
    let pick = move || {
        let sel = sw.listbox_get_selection().unwrap_or_default();
        let Some(i) = sel.split_whitespace().next().and_then(|s| s.parse::<usize>().ok()) else { return };
        let _ = lw.listbox_delete("0", "end");
        for m in MAIL[i] {
            let _ = lw.listbox_insert("end", m);
        }
    };
    let p = pick.clone();
    side.w.bind("<<ListboxSelect>>", Box::new(move |_, _| p()))?;
    side.w.listbox_set_selection("0", "0")?;
    pick();
    side.w.pack(Pack { side: Some(Side::Left), fill: Some(Fill::Y), padx: Some(8), pady: Some(8), ..Default::default() })?;
    sb.w.pack(Pack { side: Some(Side::Right), fill: Some(Fill::Y), pady: Some(8), ..Default::default() })?;
    list.w.pack(Pack { side: Some(Side::Left), fill: Some(Fill::Both), expand: Some(true), pady: Some(8), ..Default::default() })?;
    ztk.run();
    Ok(())
}
