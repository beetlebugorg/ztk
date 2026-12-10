// The labelframe example of docs/widgets/basic.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Printer tips")?;
    let tip = ztk.labelframe(&root, LabelframeOptions { text: Some("Before you print".into()),
        padx: Some(12), pady: Some(8), ..Default::default() })?;
    let m = ztk.message(&tip.w, MessageOptions { width: Some(280),
        text: Some("Clean the bed, and check that the filament turns freely.".into()),
        ..Default::default() })?;
    let t2 = tip.clone();
    let ok = ztk.button(&root, ButtonOptions { text: Some("Got it".into()), command: Some(Box::new(move |_| {
        let _ = t2.set(LabelframeOptions { text: Some("Tip read".into()), ..Default::default() });
    })), ..Default::default() })?;
    m.w.pack(Pack { anchor: Some(Anchor::W), ..Default::default() })?;
    tip.w.pack(Pack { fill: Some(Fill::X), padx: Some(16), pady: Some(16), pady_bottom: Some(8), ..Default::default() })?;
    ok.w.pack(Pack { anchor: Some(Anchor::E), padx: Some(16), ..Default::default() })?;
    ztk.run();
    Ok(())
}
