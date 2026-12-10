// The radiobutton example of docs/widgets/toggles.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use std::rc::Rc;
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Export image")?;
    ztk.style_add("Label.muted { color: var(--muted); }")?;
    let format = ztk.variable(String::from("PNG"))?;
    let quality = ztk.variable(String::from("Best"))?;
    let sum = ztk.label(&root, LabelOptions::default())?;
    let show: Rc<dyn Fn()> = {
        let (format, quality, sum) = (format.clone(), quality.clone(), sum.clone());
        Rc::new(move || {
            let text = format!("{} · {}", format.get().unwrap_or_default(), quality.get().unwrap_or_default());
            let _ = sum.set(LabelOptions { text: Some(text), ..Default::default() });
        })
    };
    let command = |show: &Rc<dyn Fn()>| -> Command {
        let show = show.clone();
        Box::new(move |_| show())
    };
    let fmt = ztk.frame(&root, FrameOptions::default())?;
    for f in ["PNG", "JPEG", "WebP"] {
        let r = ztk.radiobutton(&fmt.w, RadiobuttonOptions { text: Some(f.into()), variable: Some(format.clone()),
            value: Some(f.into()), indicatoron: Some(false), command: Some(command(&show)), ..Default::default() })?;
        r.w.pack(Pack { side: Some(Side::Left), ..Default::default() })?;
    }
    fmt.w.pack(Pack { anchor: Some(Anchor::W), padx: Some(16), pady: Some(16), pady_bottom: Some(8), ..Default::default() })?;
    for q in ["Draft", "Normal", "Best"] {
        let r = ztk.radiobutton(&root, RadiobuttonOptions { text: Some(q.into()), variable: Some(quality.clone()),
            value: Some(q.into()), command: Some(command(&show)), ..Default::default() })?;
        r.w.pack(Pack { anchor: Some(Anchor::W), padx: Some(16), ..Default::default() })?;
    }
    sum.w.class_add("muted")?;
    sum.w.pack(Pack { anchor: Some(Anchor::W), padx: Some(16), pady: Some(8), ..Default::default() })?;
    show();
    ztk.run();
    Ok(())
}
