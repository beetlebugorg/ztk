//! The cost of one call of each kind, from Rust through the C ABI. It
//! runs only on request, with a release build of libztk:
//! `cargo test --release --test bench -- --ignored --nocapture`.

use std::time::Instant;
use ztk::*;

fn time(name: &str, n: u32, mut f: impl FnMut()) {
    for _ in 0..n / 10 {
        f();
    }
    let t = Instant::now();
    for _ in 0..n {
        f();
    }
    println!("{name:<12} {:8.1} ns", t.elapsed().as_nanos() as f64 / n as f64);
}

#[test]
#[ignore]
fn bench() {
    let ztk = Ztk::new(Options { headless: true }).unwrap();
    let l = ztk.label(&ztk.root(), LabelOptions { text: Some("hi".into()), ..Default::default() }).unwrap();
    let e = ztk.ttk_entry(&ztk.root(), TtkEntryOptions::default()).unwrap();
    e.w.entry_insert("end", "hello").unwrap();
    let n = 1_000_000;
    time("GetText", n, || {
        l.get_text().unwrap();
    });
    time("EntryGet", n, || {
        e.w.entry_get().unwrap();
    });
    time("Icursor", n, || {
        e.w.entry_icursor("2").unwrap();
    });
    time("Set", n, || {
        l.set(LabelOptions { text: Some("hi".into()), width: Some(10), ..Default::default() }).unwrap();
    });
}
