// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

//! The prepared batch (`Prepared`): calls with results, new argument
//! values between runs, and an error that stops the list.

use ztk::*;

#[test]
fn prepared() {
    let ztk = Ztk::new(Options { headless: true, ..Default::default() }).unwrap();
    let e = ztk.ttk_entry(&ztk.root(), TtkEntryOptions::default()).unwrap();
    let mut p = ztk.prepare();
    let ins = p.call(ops::ENTRY_INSERT, &[Arg::Widget(&e.w), Arg::Str("end"), Arg::Str("ab")]).unwrap();
    p.call(ops::ENTRY_GET_RESULT, &[Arg::Widget(&e.w)]).unwrap();
    p.call(ops::WINFO_ISMAPPED_RESULT, &[Arg::Widget(&e.w)]).unwrap();
    p.call(ops::FONT_MEASURE_RESULT, &[Arg::Str("TkDefaultFont"), Arg::Str("abc")]).unwrap();
    assert_eq!((p.calls(), p.results()), (4, 3));
    // Nothing runs before run.
    assert_eq!(e.w.entry_get().unwrap(), "");
    p.run().unwrap();
    assert_eq!(p.text(0), "ab");
    assert!(!p.bool(1));
    assert_eq!(p.int(2), ztk.font_measure("TkDefaultFont", "abc").unwrap());
    // A new text for the insert: argument 2 after the handle and the index.
    p.set_str(ins, 2, "cd").unwrap();
    p.run().unwrap();
    assert_eq!(p.text(0), "abcd");
    // A bad index stops the list with the error of Tk.
    p.set_str(ins, 1, "nowhere").unwrap();
    assert!(matches!(p.run(), Err(Error::Refused(_))));
    // A wrong count of arguments.
    assert!(p.call(ops::ENTRY_GET_RESULT, &[]).is_err());
}
