// The tooltip example of docs/widgets/basic.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Editor")?;
    ztk.style_add("Label.muted { color: var(--muted); }")?;
    let status = ztk.variable(String::from("Point at a button to see its tip."))?;
    let tools = ztk.frame(&root, FrameOptions::default())?;
    for (text, tip, done) in [
        ("Save", "Save the document (Ctrl+S)", "Saved"),
        ("Share", "Copy a link to the document", "Link copied"),
        ("Print", "Print on the default printer", "Sent to the printer"),
    ] {
        let s = status.clone();
        let b = ztk.button(&tools.w, ButtonOptions { text: Some(text.into()), command: Some(Box::new(move |_| {
            let _ = s.set(done.to_string());
        })), ..Default::default() })?;
        b.w.tooltip(tip)?;
        b.w.pack(Pack { side: Some(Side::Left), padx: Some(4), ..Default::default() })?;
    }
    let s = ztk.label(&root, LabelOptions { textvariable: Some(status), ..Default::default() })?;
    s.w.class_add("muted")?;
    tools.w.pack(Pack { anchor: Some(Anchor::W), padx: Some(12), pady: Some(12), ..Default::default() })?;
    s.w.pack(Pack { anchor: Some(Anchor::W), padx: Some(16), ..Default::default() })?;
    ztk.run();
    Ok(())
}
