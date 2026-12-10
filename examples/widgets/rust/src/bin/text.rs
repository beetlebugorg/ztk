// The text example of docs/widgets/text.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Release notes")?;
    let t = ztk.text(&root, TextOptions { font: Some("TkDefaultFont".into()), wrap: Some(Wrap::Word), undo: Some(true),
        padx: Some(12), pady: Some(8), ..Default::default() })?;
    let tv = t.w.clone();
    let sb = ztk.scrollbar(&root, ScrollbarOptions { command: Some(Box::new(move |_, v: &View| {
        let _ = match v.action {
            ViewAction::Moveto => tv.text_yview_moveto(v.fraction),
            ViewAction::Scroll => tv.text_yview_scroll(v.number, v.what),
        };
    })), ..Default::default() })?;
    let sv = sb.w.clone();
    t.set(TextOptions { yscrollcommand: Some(Box::new(move |_, first, last| {
        let _ = sv.scrollbar_set_view(first, last);
    })), ..Default::default() })?;
    t.w.text_set_tag("title", TextTag { font: Some("TkDefaultFont 14 bold".into()), spacing3: Some(6), ..Default::default() })?;
    t.w.text_set_tag("link", TextTag { foreground: Some("#3b82f6".into()), underline: Some(true), ..Default::default() })?;
    t.w.text_set_tag("step", TextTag { lmargin1: Some(4), lmargin2: Some(22), spacing1: Some(2), ..Default::default() })?;
    t.w.text_insert_tagged("end", "ztk 1.2", "title")?;
    t.w.text_insert_tagged("end", "\n", "title")?;
    t.w.text_insert("end", "Text is faster now. ")?;
    t.w.text_insert_tagged("end", "Read more", "link")?;
    t.w.text_insert("end", "\n\n")?;
    for line in ["Type here.", "Control-z undoes a change.", "A double click selects a word."] {
        t.w.text_insert_tagged("end", "• ", "step")?;
        t.w.text_insert_tagged("end", line, "step")?;
        t.w.text_insert_tagged("end", "\n", "step")?;
    }
    for (seq, cursor) in [("<Enter>", "hand2"), ("<Leave>", "xterm")] {
        let tc = t.clone();
        t.w.text_tag_bind("link", seq, Box::new(move |_, _| {
            let _ = tc.set(TextOptions { cursor: Some(cursor.into()), ..Default::default() });
        }))?;
    }
    t.w.text_tag_add("sel", "link.first", "link.last")?;
    sb.w.pack(Pack { side: Some(Side::Right), fill: Some(Fill::Y), pady: Some(8), ..Default::default() })?;
    t.w.pack(Pack { side: Some(Side::Left), fill: Some(Fill::Both), expand: Some(true), padx: Some(8), padx_right: Some(0),
        pady: Some(8), ..Default::default() })?;
    t.w.focus()?;
    ztk.run();
    Ok(())
}
