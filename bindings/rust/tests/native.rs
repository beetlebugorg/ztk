// SPDX-License-Identifier: BSD-2-Clause
// The widgets go through the C ABI: create, set, the getters, a
// callback, a variable, and the message of a refusal.
use std::cell::Cell;
use std::rc::Rc;
use ztk::*;

#[test]
fn native_calls() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let n = Rc::new(Cell::new(0));
    let m = n.clone();
    let b = ztk
        .button(
            &ztk.root(),
            ButtonOptions { text: Some("Go".into()), width: Some(7), command: Some(Box::new(move |_| m.set(m.get() + 1))), ..Default::default() },
        )
        .unwrap();
    ztk.eval(&[&b.w.path, "invoke"]).unwrap();
    assert_eq!(n.get(), 1);
    assert_eq!(b.get_text().unwrap(), "Go");
    assert_eq!(b.get_width().unwrap(), 7);
    b.set(ButtonOptions { state: Some(State::Disabled), ..Default::default() }).unwrap();
    assert_eq!(b.get_state().unwrap(), State::Disabled);
    let name = ztk.variable(String::from("ada")).unwrap();
    let e = ztk.entry(&ztk.root(), EntryOptions { textvariable: Some(name.clone()), ..Default::default() }).unwrap();
    ztk.eval(&[&e.w.path, "insert", "end", "!"]).unwrap();
    assert_eq!(name.get().unwrap(), "ada!");
    let s = ztk.scale(&ztk.root(), ScaleOptions { from: Some(0.0), to: Some(10.0), resolution: Some(0.5), ..Default::default() }).unwrap();
    assert_eq!(s.get_resolution().unwrap(), 0.5);
    let l = ztk.label(&ztk.root(), LabelOptions::default()).unwrap();
    match l.set(LabelOptions { foreground: Some("nocolor".into()), ..Default::default() }) {
        Err(Error::Refused(m)) => assert!(m.contains("nocolor"), "{m}"),
        r => panic!("{r:?}"),
    }
    ztk.eval(&["destroy", &l.w.path]).unwrap();
    assert!(matches!(l.get_text(), Err(Error::Destroyed)));
}

#[test]
fn new_kinds() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let top = ztk.toplevel(&ztk.root(), ToplevelOptions { class_: Some("Tool".into()), ..Default::default() }).unwrap();
    assert_eq!(top.get_class().unwrap(), "Tool");
    let p = ztk.progressbar(&top.w, ProgressbarOptions { maximum: Some(50.0), value: Some(20.0), ..Default::default() }).unwrap();
    assert_eq!(p.get_value().unwrap(), 20.0);
    let b = ztk.ttk_button(&top.w, TtkButtonOptions { text: Some("OK".into()), ..Default::default() }).unwrap();
    assert_eq!(b.get_text().unwrap(), "OK");
    ztk.canvas(&top.w, CanvasOptions::default()).unwrap();
    ztk.treeview(&top.w, TreeviewOptions::default()).unwrap();
}

#[test]
fn word_callbacks() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let last = Rc::new(Cell::new(-1.0));
    let l2 = last.clone();
    let lb = ztk
        .listbox(
            &ztk.root(),
            ListboxOptions { height: Some(2), yscrollcommand: Some(Box::new(move |_, _, l| l2.set(l))), ..Default::default() },
        )
        .unwrap();
    lb.w.pack(Pack::default()).unwrap();
    ztk.eval(&[&lb.w.path, "insert", "end", "a", "b", "c", "d"]).unwrap();
    ztk.update().unwrap();
    assert_eq!(last.get(), 0.5);
    let e = ztk
        .entry(
            &ztk.root(),
            EntryOptions {
                validate: Some("key".into()),
                validatecommand: Some(Box::new(|_, v| !v.change.chars().any(|c| c.is_ascii_digit()))),
                ..Default::default()
            },
        )
        .unwrap();
    ztk.eval(&[&e.w.path, "insert", "end", "ab7"]).unwrap();
    ztk.eval(&[&e.w.path, "insert", "end", "c"]).unwrap();
    assert_eq!(ztk.eval(&[&e.w.path, "get"]).unwrap(), "c");
}

#[test]
fn geometry() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let f = ztk.frame(&ztk.root(), FrameOptions::default()).unwrap();
    let l = ztk.label(&ztk.root(), LabelOptions { text: Some("a".into()), ..Default::default() }).unwrap();
    l.w.pack(Pack { side: Some(Side::Left), padx: Some(16), padx_right: Some(0), in_: Some(f.w.clone()), ..Default::default() }).unwrap();
    let info = |w: &str, opt: &str| ztk.eval(&["eval", &format!("dict get [pack info {w}] {opt}")]).unwrap();
    assert_eq!(info(&l.w.path, "-padx"), "16 0");
    assert_eq!(info(&l.w.path, "-in"), f.w.path);
    l.w.pack_forget().unwrap();
    let g = ztk.label(&f.w, LabelOptions::default()).unwrap();
    g.w.grid(Grid { row: Some(1), column: Some(2), ..Default::default() }).unwrap();
    f.w.grid_columnconfigure(2, GridLine { weight: Some(3), ..Default::default() }).unwrap();
    assert_eq!(ztk.eval(&["grid", "columnconfigure", &f.w.path, "2", "-weight"]).unwrap(), "3");
    let p = ztk.label(&ztk.root(), LabelOptions::default()).unwrap();
    p.w.place(Place { relx: Some(0.5), anchor: Some(Anchor::Center), ..Default::default() }).unwrap();
    assert_eq!(ztk.eval(&["eval", &format!("dict get [place info {}] -relx", p.w.path)]).unwrap(), "0.5");
}

#[test]
fn bind() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let l = ztk.label(&ztk.root(), LabelOptions { text: Some("click".into()), width: Some(20), height: Some(4), ..Default::default() }).unwrap();
    l.w.pack(Pack::default()).unwrap();
    ztk.update().unwrap();
    let got = Rc::new(Cell::new((0, 0, 0)));
    let g = got.clone();
    l.w.bind("<Button-1>", Box::new(move |_, e| g.set((e.x, e.y, e.button)))).unwrap();
    l.w.event_generate("<Button-1>", EventGenerate { x: Some(5), y: Some(7), ..Default::default() }).unwrap();
    assert_eq!(got.get(), (5, 7, 1));
}

#[test]
fn commands() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let root = ztk.root();
    let e = ztk.entry(&root, EntryOptions { width: Some(12), ..Default::default() }).unwrap();
    e.w.pack(Pack::default()).unwrap();
    ztk.update().unwrap();
    e.w.focus().unwrap();
    assert_eq!(ztk.eval(&["focus"]).unwrap(), e.w.path);
    root.clipboard_clear().unwrap();
    root.clipboard_append("-copied").unwrap();
    assert_eq!(root.clipboard_get().unwrap(), "-copied");
    root.wm_title("Tools").unwrap();
    assert_eq!(ztk.eval(&["wm", "title", "."]).unwrap(), "Tools");
    assert_eq!(e.w.winfo_class().unwrap(), "Entry");
    assert!(e.w.winfo_ismapped().unwrap());
    assert!(e.w.winfo_reqwidth().unwrap() > 0);
}

#[test]
fn app_calls() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let p = ztk.toast("Saved", Toast { duration: Some(50) }).unwrap();
    assert_eq!(ztk.eval(&["winfo", "class", &p]).unwrap(), "Label");
    ztk.has("tray").unwrap();
    assert!(!ztk.platform_os().unwrap().is_empty());
    assert!(!ztk.platform_form().unwrap().is_empty());
    let b = ztk.button(&ztk.root(), ButtonOptions { text: Some("Go".into()), ..Default::default() }).unwrap();
    b.w.tooltip("Runs it").unwrap();
    let m = ztk.menu(&ztk.root(), MenuOptions { tearoff: Some(false), ..Default::default() }).unwrap();
    m.w.popup(10, 10).unwrap();
    ztk.eval(&[&m.w.path, "unpost"]).unwrap();
}

#[test]
fn after() {
    use std::cell::Cell;
    use std::rc::Rc;
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let n = Rc::new(Cell::new(0));
    let (a, b, c) = (n.clone(), n.clone(), n.clone());
    ztk.after(0, Box::new(move |_| a.set(a.get() + 1))).unwrap();
    ztk.after_idle(Box::new(move |_| b.set(b.get() + 1))).unwrap();
    let id = ztk.after(10000, Box::new(move |_| c.set(c.get() + 1))).unwrap();
    ztk.after_cancel(&id).unwrap();
    ztk.eval(&["after", "5", "set ::done 1"]).unwrap();
    ztk.eval(&["vwait", "::done"]).unwrap();
    ztk.update().unwrap();
    assert_eq!(n.get(), 2);
    // The data of the two that ran is free: only the clone of the canceled
    // one and n stay.
    assert_eq!(Rc::strong_count(&n), 2);
}

#[test]
fn style_calls() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let id = ztk.style_add(".big { font-size: 30px; }").unwrap();
    assert!(id.starts_with("style"));
    ztk.style_remove(&id).unwrap();
    ztk.style_set_scheme("dark").unwrap();
    assert_eq!(ztk.style_scheme().unwrap(), "dark");
    assert!(ztk.style_set_scheme("purple").is_err());
    let b = ztk.button(&ztk.root(), ButtonOptions { text: Some("Go".into()), ..Default::default() }).unwrap();
    b.w.class_add("big").unwrap();
    assert_eq!(b.w.classes().unwrap(), "big");
    b.w.class_clear().unwrap();
    ztk.ttk_style_configure("Big.TButton", "-foreground", "red").unwrap();
    assert_eq!(ztk.ttk_style_lookup("Big.TButton", "-foreground").unwrap(), "red");
}

#[test]
fn var_watch() {
    use std::cell::Cell;
    use std::rc::Rc;
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let v = ztk.variable(String::from("a")).unwrap();
    let n = Rc::new(Cell::new(0));
    let m = n.clone();
    let id = v.watch(Box::new(move |_| m.set(m.get() + 1))).unwrap();
    v.set("b".into()).unwrap();
    ztk.eval(&["set", &v.name, "c"]).unwrap();
    assert_eq!(n.get(), 2);
    v.unwatch(&id).unwrap();
    v.set("d".into()).unwrap();
    assert_eq!(n.get(), 2);
}

#[test]
fn widget_methods() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let e = ztk.ttk_entry(&ztk.root(), Default::default()).unwrap();
    e.w.entry_insert("end", "hello world").unwrap();
    e.w.entry_delete("5", "end").unwrap();
    assert_eq!(e.w.entry_get().unwrap(), "hello");
    let c = ztk.canvas(&ztk.root(), Default::default()).unwrap();
    let id = c.w.canvas_create_item("oval", "0 0 10 10", CanvasItem { fill: Some("red".into()), ..Default::default() }).unwrap();
    c.w.canvas_itemconfigure(&id, "-fill", "blue").unwrap();
    assert_eq!(c.w.canvas_itemcget(&id, "-fill").unwrap(), "blue");
    let tv = ztk.treeview(&ztk.root(), Default::default()).unwrap();
    let top = tv.w.treeview_insert("", "end", TreeItem { text: Some("Docs".into()), ..Default::default() }).unwrap();
    let kid = tv.w.treeview_insert(&top, "end", TreeItem::default()).unwrap();
    assert_eq!(tv.w.treeview_children(&top).unwrap(), kid);
    let pb = ztk.progressbar(&ztk.root(), Default::default()).unwrap();
    pb.w.progressbar_step(25.0).unwrap();
}
