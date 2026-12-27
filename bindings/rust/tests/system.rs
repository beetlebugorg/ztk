use ztk::*;

/// The ztk:: calls of the clock, the pictures, and the limits.
#[test]
fn system_calls() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    let l = ztk.label(&ztk.root(), LabelOptions { text: Some("pic".into()), ..Default::default() }).unwrap();
    l.w.pack(Pack::default()).unwrap();
    ztk.update().unwrap();
    ztk.clock_set(1000).unwrap();
    assert_eq!(ztk.clock_get().unwrap(), 1000);
    assert!(l.w.snapshot().unwrap().starts_with("iVBORw0KGgo"));
    assert!(l.w.snapshot_as(SnapshotFormat::Pdf).unwrap().starts_with("JVBERi"));
    assert_eq!(ztk.limit_compute(1000, "expr {2 + 2}").unwrap(), "4");
    assert!(ztk.limit_compute(50, "while 1 {}").is_err());
}
