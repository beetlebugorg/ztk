use std::cell::Cell;
use std::rc::Rc;
use ztk::*;

#[test]
fn notebook_and_menu() {
    let ui = Ui::new(Options { headless: true }).unwrap();
    let nb = ui.notebook(&ui.root(), NotebookOptions::default()).unwrap();
    let a = ui.frame(&nb.w, FrameOptions::default()).unwrap();
    let b = ui.frame(&nb.w, FrameOptions::default()).unwrap();
    nb.add(&a.w, Tab { text: Some("General".into()), ..Default::default() }).unwrap();
    nb.add(&b.w, Tab { text: Some("Advanced".into()), ..Default::default() }).unwrap();
    nb.select(&b.w).unwrap();
    assert_eq!(nb.selected().unwrap(), Some(1));
    let bar = ui.menu(&ui.root(), MenuOptions { tearoff: Some(false), ..Default::default() }).unwrap();
    let file = ui.menu(&bar.w, MenuOptions { tearoff: Some(false), ..Default::default() }).unwrap();
    let opened = Rc::new(Cell::new(0));
    let o = opened.clone();
    file.add_command("Open", move |_| o.set(o.get() + 1)).unwrap();
    let wrap = ui.variable(false).unwrap();
    file.add_checkbutton("Wrap", &wrap).unwrap();
    bar.add_cascade("File", &file).unwrap();
    bar.attach(&ui.root()).unwrap();
    file.invoke(0).unwrap();
    file.invoke(1).unwrap();
    assert_eq!(opened.get(), 1);
    assert!(wrap.get().unwrap());
    assert_eq!(file.count().unwrap(), 2);
}
