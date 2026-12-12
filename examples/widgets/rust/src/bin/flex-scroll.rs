// The flex-scroll example of docs/flex.md in Rust: 40 rows in a column that scrolls, from the CSS of a frame.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Scroll")?;
    ztk.style_add(
        "Frame.list { display: flex; flex-direction: column; overflow-y: auto; gap: 4px; padding: 8px; }\n\
         Frame.list > Label { padding: 10px; border: 1px solid var(--border); border-radius: 6px; }\n",
    )?;
    let list = ztk.frame(&root, FrameOptions::default())?;
    list.w.class_add("list")?;
    list.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() })?;
    for i in 1..=40 {
        ztk.label(&list.w, LabelOptions { text: Some(format!("Row {}", i)), anchor: Some(Anchor::W), ..Default::default() })?;
    }
    ztk.run();
    Ok(())
}
