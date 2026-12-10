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
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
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
        e.w.entry_set_cursor("2").unwrap();
    });
    time("Set", n, || {
        l.set(LabelOptions { text: Some("hi".into()), width: Some(10), ..Default::default() }).unwrap();
    });
    // The calls with a typed path in libztk (src/abi_fast.zig).
    let f = ztk.frame(&ztk.root(), FrameOptions::default()).unwrap();
    time("Pack", n, || {
        f.w.pack(Pack { side: Some(Side::Left), padx: Some(2), ..Default::default() }).unwrap();
    });
    // In a frame of its own: the root has windows of pack.
    let gp = ztk.frame(&ztk.root(), FrameOptions::default()).unwrap();
    let g = ztk.frame(&gp.w, FrameOptions::default()).unwrap();
    time("Grid", n, || {
        g.w.grid(Grid { row: Some(1), column: Some(2), sticky: Some("nsew".into()), padx: Some(2), ..Default::default() }).unwrap();
    });
    let c = ztk.canvas(&ztk.root(), CanvasOptions::default()).unwrap();
    ztk.eval(&[&c.w.path, "create", "rectangle", "10", "10", "20", "20"]).unwrap();
    time("CanvasMove", n, || {
        c.w.canvas_move("1", 1, 0).unwrap();
    });
    time("CanvasCoords", n, || {
        c.w.canvas_coords("1", "10 10 20 20").unwrap();
    });
    // 100 moves in a Prepared, run again with a new dx: the time is for
    // one call.
    let mut p = ztk.prepare();
    for _ in 0..100 {
        p.call(ops::CANVAS_MOVE, &[Arg::Widget(&c.w), Arg::Str("1"), Arg::Int(1), Arg::Int(0)]).unwrap();
    }
    let mut dx = 0;
    time("PrepMove x100", n / 100, || {
        dx ^= 1;
        p.set_int(0, 2, dx);
        p.run().unwrap();
    });
    // 50 pairs of icursor and get in a Prepared.
    let mut q = ztk.prepare();
    for _ in 0..50 {
        q.call(ops::ENTRY_SET_CURSOR, &[Arg::Widget(&e.w), Arg::Str("2")]).unwrap();
        q.call(ops::ENTRY_GET_RESULT, &[Arg::Widget(&e.w)]).unwrap();
    }
    time("PrepGet x100", n / 100, || {
        q.run().unwrap();
    });
    let mut k = 0;
    time("CanvasItemcfg", n, || {
        k += 1;
        c.w.canvas_set_item("1", "-fill", if k & 1 == 1 { "red" } else { "blue" }).unwrap();
    });
}
