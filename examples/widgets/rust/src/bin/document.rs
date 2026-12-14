// The document example of docs/commands/document.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use std::rc::Rc;
use ztk::*;

fn main() -> Result<()> {
    let ztk = Rc::new(Ztk::new(Options::default())?);
    let root = ztk.root();
    let title = ztk.label(&root, LabelOptions { anchor: Some(Anchor::W), ..Default::default() })?;
    let bar = ztk.frame(&root, FrameOptions::default())?;
    for label in ["New", "Open…", "Save"] {
        let z = ztk.clone();
        let command: Command = Box::new(move |_| {
            let _ = match label {
                "New" => z.document_new("doc"),
                "Save" => z.document_save("doc"),
                _ => z.document_open("doc", ""),
            };
        });
        let b = ztk.button(&bar.w, ButtonOptions { text: Some(label.into()), command: Some(command), ..Default::default() })?;
        b.w.pack(Pack { side: Some(Side::Left), padx: Some(0), padx_right: Some(6), ..Default::default() })?;
    }
    let text = ztk.text(&root, TextOptions { width: Some(30), height: Some(5), undo: Some(true), ..Default::default() })?;
    let top = || Pack { fill: Some(Fill::X), padx: Some(8), pady: Some(8), pady_bottom: Some(0), ..Default::default() };
    title.w.pack(top())?;
    bar.w.pack(top())?;
    text.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), padx: Some(8), pady: Some(8), ..Default::default() })?;
    // History: each edit, undo, and redo of the text sets the modified state.
    ztk.document_create("doc", DocumentOptions { app: Some("Notes".into()), filetypes: Some("{Text .txt}".into()),
        defaultextension: Some(".txt".into()), history: Some(text.w.clone()), ..Default::default() })?;
    let t = text.clone();
    ztk.document_set_read_command("doc", Box::new(move |_, path| {
        if let Ok(data) = std::fs::read_to_string(path) {
            let _ = t.w.text_replace("1.0", "end", &data);
            let _ = t.w.text_edit_reset();
        }
    }))?;
    let t = text.clone();
    ztk.document_set_write_command("doc", Box::new(move |_, path| {
        if let Ok(s) = t.w.text_get("1.0", "end-1c") {
            let _ = std::fs::write(path, s);
        }
    }))?;
    let t = text.clone();
    ztk.document_set_new_command("doc", Box::new(move |_| {
        let _ = t.w.text_delete("1.0", "end");
        let _ = t.w.text_edit_reset();
    }))?;
    // The label shows the title of the window, which the document sets.
    let show_title = {
        let (r, l) = (root.clone(), title.clone());
        move || {
            if let Ok(s) = r.wm_get_title() {
                let _ = l.set(LabelOptions { text: Some(s), ..Default::default() });
            }
        }
    };
    show_title();
    ztk.document_set_changed_command("doc", Box::new(move |_| show_title()))?;
    ztk.run();
    Ok(())
}
