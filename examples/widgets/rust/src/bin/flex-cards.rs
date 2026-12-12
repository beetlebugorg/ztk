// The flex-cards example of docs/flex.md in Rust: six cards that wrap, from the CSS of a frame.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Cards")?;
    ztk.style_add(
        "Frame.cards { display: flex; flex-wrap: wrap; align-content: flex-start; gap: 8px; padding: 8px; }\n\
         Frame.cards > Label { flex: 1 1 100px; padding: 12px; border: 1px solid var(--border); border-radius: 8px; }\n",
    )?;
    let cards = ztk.frame(&root, FrameOptions::default())?;
    cards.w.class_add("cards")?;
    cards.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() })?;
    for planet in ["Mercury", "Venus", "Earth", "Mars", "Jupiter", "Saturn"] {
        ztk.label(&cards.w, LabelOptions { text: Some(planet.into()), ..Default::default() })?;
    }
    ztk.run();
    Ok(())
}
