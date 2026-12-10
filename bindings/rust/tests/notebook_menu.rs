use std::cell::Cell;
use std::rc::Rc;
use ztk::*;

#[test]
fn notebook_and_menu() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    let nb = ztk.notebook(&ztk.root(), NotebookOptions::default()).unwrap();
    let a = ztk.frame(&nb.w, FrameOptions::default()).unwrap();
    let b = ztk.frame(&nb.w, FrameOptions::default()).unwrap();
    nb.add(&a.w, &NotebookTabOptions { text: Some("General".into()), ..Default::default() }).unwrap();
    nb.add(&b.w, &NotebookTabOptions { text: Some("Advanced".into()), ..Default::default() }).unwrap();
    nb.select(&b.w).unwrap();
    assert_eq!(nb.get_selected().unwrap().map(|w| w.path), Some(b.w.path.clone()));
    assert_eq!(nb.get_tab_text(&a.w).unwrap(), "General");
    // The errors of the native calls.
    assert!(matches!(nb.add(&nb.w, &NotebookTabOptions::default()), Err(Error::Native(Code::CannotManage))));
    nb.set_tab(&a.w, &NotebookTabOptions { state: Some(NotebookTabState::Disabled), ..Default::default() }).unwrap();
    assert!(matches!(nb.select(&a.w), Err(Error::Native(Code::PageDisabled))));
    assert_eq!(nb.get_tab_state(&a.w).unwrap(), NotebookTabState::Disabled);
    let c = ztk.frame(&nb.w, FrameOptions::default()).unwrap();
    assert!(matches!(nb.index(&c.w), Err(Error::Native(Code::NotAPage))));
    let bar = ztk.menu(&ztk.root(), MenuOptions { tearoff: Some(false), ..Default::default() }).unwrap();
    let file = ztk.menu(&bar.w, MenuOptions { tearoff: Some(false), ..Default::default() }).unwrap();
    let opened = Rc::new(Cell::new(0));
    let o = opened.clone();
    file.add_command("Open", move |_| o.set(o.get() + 1)).unwrap();
    let wrap = ztk.variable(false).unwrap();
    file.add_checkbutton("Wrap", &wrap).unwrap();
    bar.add_cascade("File", &file).unwrap();
    bar.attach(&ztk.root()).unwrap();
    file.invoke(0).unwrap();
    file.invoke(1).unwrap();
    assert_eq!(opened.get(), 1);
    assert!(wrap.get().unwrap());
    assert_eq!(file.count().unwrap(), 2);
}
