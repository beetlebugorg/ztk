// The checkbutton example of docs/widgets/toggles.md in Rust.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
use std::rc::Rc;
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    let root = ztk.root();
    ztk.title("Backup")?;
    let nightly = ztk.checkbutton(&root, CheckbuttonOptions { text: Some("Back up every night".into()),
        variable: Some(ztk.variable(true)?), ..Default::default() })?;
    nightly.w.class_add("switch")?;
    let mut folders = Vec::new();
    for i in 0..3 {
        folders.push(ztk.variable(i != 2)?);
    }
    let folders = Rc::new(folders);
    let all = Rc::new(std::cell::OnceCell::<Checkbutton>::new());
    // All folders turns each folder on or off.
    let set_all: Command = {
        let (all, folders) = (all.clone(), folders.clone());
        Box::new(move |_| {
            let on = all.get().and_then(|a| a.get_value().ok()) == Some(CheckbuttonTristate::On);
            for f in folders.iter() {
                let _ = f.set(on);
            }
        })
    };
    // All folders shows on, off, or mixed from the count of the folders.
    let count: Rc<dyn Fn()> = {
        let (all, folders) = (all.clone(), folders.clone());
        Rc::new(move || {
            let n = folders.iter().filter(|f| f.get().unwrap_or(false)).count();
            let v = match n {
                0 => CheckbuttonTristate::Off,
                3 => CheckbuttonTristate::On,
                _ => CheckbuttonTristate::Mixed,
            };
            if let Some(a) = all.get() {
                let _ = a.set_value(v);
            }
        })
    };
    let a = ztk.checkbutton(&root, CheckbuttonOptions { text: Some("All folders".into()),
        variable: Some(ztk.variable(false)?), command: Some(set_all), ..Default::default() })?;
    let _ = all.set(a.clone());
    let top = || Pack { anchor: Some(Anchor::W), padx: Some(16), pady: Some(16), pady_bottom: Some(4), ..Default::default() };
    nightly.w.pack(top())?;
    a.w.pack(top())?;
    for (i, name) in ["Documents", "Photos", "Music"].into_iter().enumerate() {
        let count = count.clone();
        let c = ztk.checkbutton(&root, CheckbuttonOptions { text: Some(name.into()), variable: Some(folders[i].clone()),
            command: Some(Box::new(move |_| count())), ..Default::default() })?;
        c.w.pack(Pack { anchor: Some(Anchor::W), padx: Some(40), padx_right: Some(16), ..Default::default() })?;
    }
    count();
    ztk.run();
    Ok(())
}
