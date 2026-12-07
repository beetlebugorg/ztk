// SPDX-License-Identifier: BSD-2-Clause
// The widgets go through the C ABI: create, set, the getters, a
// callback, a variable, and the message of a refusal.
use std::cell::Cell;
use std::rc::Rc;
use ztk::*;

#[test]
fn native_calls() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let n = Rc::new(Cell::new(0));
    let m = n.clone();
    let b = ui
        .button(
            &ui.root(),
            ButtonOptions { text: Some("Go".into()), width: Some(7), command: Some(Box::new(move |_| m.set(m.get() + 1))), ..Default::default() },
        )
        .unwrap();
    ui.eval(&[&b.w.path, "invoke"]).unwrap();
    assert_eq!(n.get(), 1);
    assert_eq!(b.get_text().unwrap(), "Go");
    assert_eq!(b.get_width().unwrap(), 7);
    b.set(ButtonOptions { state: Some(State::Disabled), ..Default::default() }).unwrap();
    assert_eq!(b.get_state().unwrap(), State::Disabled);
    let name = ui.variable(String::from("ada")).unwrap();
    let e = ui.entry(&ui.root(), EntryOptions { textvariable: Some(name.clone()), ..Default::default() }).unwrap();
    ui.eval(&[&e.w.path, "insert", "end", "!"]).unwrap();
    assert_eq!(name.get().unwrap(), "ada!");
    let s = ui.scale(&ui.root(), ScaleOptions { from: Some(0.0), to: Some(10.0), resolution: Some(0.5), ..Default::default() }).unwrap();
    assert_eq!(s.get_resolution().unwrap(), 0.5);
    let l = ui.label(&ui.root(), LabelOptions::default()).unwrap();
    match l.set(LabelOptions { foreground: Some("nocolor".into()), ..Default::default() }) {
        Err(Error::Refused(m)) => assert!(m.contains("nocolor"), "{m}"),
        r => panic!("{r:?}"),
    }
    ui.eval(&["destroy", &l.w.path]).unwrap();
    assert!(matches!(l.get_text(), Err(Error::Destroyed)));
}
