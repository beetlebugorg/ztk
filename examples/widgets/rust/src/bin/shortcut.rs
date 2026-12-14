// The shortcut example of docs/commands/shortcut.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use std::rc::Rc;
use ztk::*;

fn main() -> Result<()> {
    let ztk = Rc::new(Ztk::new(Options::default())?);
    let root = ztk.root();
    let status = ztk.variable(String::from("Press a key"))?;
    let actions = [("undo", "Primary+Z", "Undo"), ("redo", "Shift+Primary+Z Primary+Y", "Redo"), ("delete", "Delete", "Delete")];
    // The menu and the button run the action of the table.
    let invoke = |name: &'static str| -> Option<Command> {
        let z = ztk.clone();
        Some(Box::new(move |_| {
            let _ = z.shortcut_invoke(name);
        }))
    };
    let plain = || MenuOptions { tearoff: Some(false), ..Default::default() };
    let bar = ztk.menu(&root, plain())?;
    let menu = ztk.menu(&bar.w, plain())?;
    bar.w.menu_add("cascade", MenuEntry { label: Some("Edit".into()), menu: Some(menu.w.path.clone()), ..Default::default() })?;
    for (name, keys, label) in actions {
        ztk.shortcut_add(name, keys, Shortcut { label: Some(label.into()), ..Default::default() })?;
        let s = status.clone();
        ztk.shortcut_command(name, Box::new(move |_| {
            let _ = s.set(label.to_string());
        }))?;
        let acc = ztk.shortcut_accelerator(name)?;
        menu.w.menu_add("command", MenuEntry { label: Some(label.into()), accelerator: Some(acc), command: invoke(name), ..Default::default() })?;
    }
    bar.attach(&root)?;
    let b = ztk.ttk_button(&root, TtkButtonOptions { text: Some("Undo".into()), command: invoke("undo"), ..Default::default() })?;
    b.w.tooltip(&ztk.shortcut_tip("undo")?)?;
    let label = ztk.ttk_label(&root, TtkLabelOptions { textvariable: Some(status.clone()), ..Default::default() })?;
    let pad = || Pack { padx: Some(12), pady: Some(12), ..Default::default() };
    b.w.pack(pad())?;
    label.w.pack(pad())?;
    root.shortcut_bind()?;
    ztk.run();
    Ok(())
}
