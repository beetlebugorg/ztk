// The flex-page example of docs/flex.md in Rust: a header, three columns, and a footer, from the CSS of two frames.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Page")?;
    ztk.style_add(
        "Frame.page { display: flex; flex-direction: column; }\n\
         Frame.page > Label { padding: 8px; background-color: var(--accent); color: var(--accent-fg); }\n\
         Frame.middle { display: flex; flex: 1; gap: 8px; padding: 8px; }\n\
         Frame.middle > Label { width: 80px; border: 1px solid var(--border); border-radius: 6px; }\n\
         Frame.middle > Label.main { flex: 1; }\n",
    )?;
    let page = ztk.frame(&root, FrameOptions::default())?;
    page.w.class_add("page")?;
    page.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() })?;
    let label = |parent: &Widget, text: &str| ztk.label(parent, LabelOptions { text: Some(text.into()), ..Default::default() });
    label(&page.w, "Header")?;
    let middle = ztk.frame(&page.w, FrameOptions::default())?;
    middle.w.class_add("middle")?;
    label(&middle.w, "Nav")?;
    label(&middle.w, "Content")?.w.class_add("main")?;
    label(&middle.w, "Side")?;
    label(&page.w, "Footer")?;
    ztk.run();
    Ok(())
}
