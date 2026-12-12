// The flex-toolbar example of docs/flex.md in Rust: a toolbar with the flex command: a space that grows pushes the search field to the right end.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Toolbar")?;
    let bar = ztk.frame(&root, FrameOptions::default())?;
    bar.w.pack(Pack { fill: Some(Fill::X), ..Default::default() })?;
    bar.w.flex_container(FlexBox { gap: Some("8".into()), padding: Some("8".into()), align_: Some("center".into()), ..Default::default() })?;
    let new = ztk.ttk_button(&bar.w, TtkButtonOptions { text: Some("New".into()), ..Default::default() })?;
    let open = ztk.ttk_button(&bar.w, TtkButtonOptions { text: Some("Open".into()), ..Default::default() })?;
    let space = ztk.frame(&bar.w, FrameOptions::default())?;
    let find = ztk.ttk_entry(&bar.w, TtkEntryOptions { width: Some(12), ..Default::default() })?;
    new.w.flex_item(FlexItem { shrink: Some(0.0), ..Default::default() })?;
    open.w.flex_item(FlexItem { shrink: Some(0.0), ..Default::default() })?;
    space.w.flex_item(FlexItem { grow: Some(1.0), ..Default::default() })?;
    find.w.flex_item(FlexItem { basis: Some("120".into()), ..Default::default() })?;
    ztk.run();
    Ok(())
}
