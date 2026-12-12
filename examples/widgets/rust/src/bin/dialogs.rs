// The dialogs example of docs/widgets/dialogs.md in Rust: a message box
// and a color chooser from the commands of two buttons.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use std::rc::Rc;
use ztk::*;

fn main() -> Result<()> {
    // The commands call the dialogs of the app, so they share it.
    let ztk = Rc::new(Ztk::new(Options::default())?);
    let root = ztk.root();
    ztk.title("Draft.txt")?;
    Toplevel { w: root.clone() }.set(ToplevelOptions { padx: Some(16), pady: Some(16), ..Default::default() })?;
    let banner = ztk.frame(&root, FrameOptions { padx: Some(12), pady: Some(8), ..Default::default() })?;
    let l = ztk.label(&banner.w, LabelOptions { text: Some("Your changes are not saved.".into()), ..Default::default() })?;
    l.w.pack(Pack { anchor: Some(Anchor::W), ..Default::default() })?;
    banner.w.class_add("banner")?;
    let app = ztk.clone();
    let close: Command = Box::new(move |_| {
        let r = app.message_box(MessageBox { message: Some("Save the changes?".into()),
            detail: Some("The changes are lost when you close the window.".into()),
            type_: Some("yesnocancel".into()), icon: Some("question".into()), ..Default::default() });
        match r.as_deref() {
            Ok("yes") => { let _ = app.toast("Saved", Toast::default()); }
            Ok("no") => { let _ = app.toast("Not saved", Toast::default()); }
            _ => {}
        }
    });
    let (app, b) = (ztk.clone(), banner.clone());
    let color: Command = Box::new(move |_| {
        if let Ok(c) = app.choose_color(ChooseColor { initialcolor: Some("#2563eb".into()), ..Default::default() }) {
            if !c.is_empty() {
                let _ = b.set(FrameOptions { background: Some(c), ..Default::default() });
            }
        }
    });
    let close = ztk.button(&root, ButtonOptions { text: Some("Close…".into()), command: Some(close), ..Default::default() })?;
    let color = ztk.button(&root, ButtonOptions { text: Some("Banner color…".into()), command: Some(color), ..Default::default() })?;
    close.w.class_add("primary")?;
    banner.w.pack(Pack { fill: Some(Fill::X), pady: Some(0), pady_bottom: Some(12), ..Default::default() })?;
    for b in [&close, &color] {
        b.w.pack(Pack { side: Some(Side::Left), anchor: Some(Anchor::N), padx: Some(0), padx_right: Some(8), ..Default::default() })?;
    }
    ztk.run();
    Ok(())
}
