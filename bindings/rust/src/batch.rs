// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

//! A prepared batch: a list of calls of the C ABI, made once, that `run`
//! runs in one call into C (`ztk_batch_run`, bindings/c/ztk/batch.h).
//! Each call is an op of `ops` (batch_gen.rs) and its arguments, one
//! 64-bit word each. A call can get new argument values between the runs
//! (`set_int`, `set_str`, ...), and each call with a result writes it
//! into a slot of the batch, which `int`, `float`, `bool`, and `text`
//! read after a run: a result costs no call of its own into C.

use crate::abi_gen::{check, handle, ui_of, ZtkUi};
use crate::batch_gen::shape_of;
use crate::{Error, Result, Widget, Ztk};
use std::ffi::{c_int, c_void, CString};

pub use crate::batch_gen as ops;

extern "C" {
    fn ztk_batch_run(ui: *mut ZtkUi, list: *const u64, len: usize, done: *mut usize, results: *mut u64, n_results: usize) -> c_int;
}

/// The type of the result of an op.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Res {
    None,
    Int,
    Float,
    Bool,
    Text,
}

/// An argument of a call of a `Prepared`.
pub enum Arg<'a> {
    Widget(&'a Widget),
    Int(i64),
    Float(f64),
    Bool(bool),
    Str(&'a str),
    /// The address of a struct of the C ABI, such as a `ztk_pack_options`,
    /// which must live while the batch runs.
    Ptr(*const c_void),
}

/// A list of calls of the C ABI, made once, that `run` runs again and
/// again in one call into C each time.
pub struct Prepared {
    ui: *mut ZtkUi,
    list: Vec<u64>,
    /// The word of the op of each call.
    calls: Vec<usize>,
    /// The first word of the slot of each result, and its type.
    slots: Vec<(usize, Res)>,
    res: Vec<u64>,
    /// The strings of the arguments, until the drop.
    strings: Vec<CString>,
}

impl Ztk {
    /// An empty `Prepared` of the app.
    pub fn prepare(&self) -> Prepared {
        Prepared { ui: ui_of(self.interp), list: Vec::new(), calls: Vec::new(), slots: Vec::new(), res: Vec::new(), strings: Vec::new() }
    }
}

impl Prepared {
    /// Puts the call `op` with `args` at the end of the list, and runs
    /// nothing. It gives the index of the call; for an op with a result
    /// (`ops::..._RESULT`), the index of its result is the count of the
    /// results before it, `results() - 1` after the call.
    pub fn call(&mut self, op: u64, args: &[Arg]) -> Result<usize> {
        let (res, n) = shape_of(op).ok_or(Error::Native(crate::Code::BadArgument))?;
        if args.len() != n {
            return Err(Error::Native(crate::Code::BadArgument));
        }
        let mut words = Vec::with_capacity(n + 2);
        words.push(op);
        for a in args {
            words.push(self.word(a)?);
        }
        if res != Res::None {
            let slot = self.res.len();
            self.res.resize(slot + if res == Res::Text { 2 } else { 1 }, 0);
            self.slots.push((slot, res));
            words.push(slot as u64);
        }
        self.calls.push(self.list.len());
        self.list.extend_from_slice(&words);
        Ok(self.calls.len() - 1)
    }

    fn word(&mut self, a: &Arg) -> Result<u64> {
        Ok(match a {
            Arg::Widget(w) => handle(self.ui, w)?,
            Arg::Int(v) => *v as u64,
            Arg::Float(v) => v.to_bits(),
            Arg::Bool(v) => u64::from(*v),
            Arg::Str(s) => {
                let c = CString::new(*s).map_err(|_| Error::Native(crate::Code::BadArgument))?;
                let p = c.as_ptr() as u64;
                self.strings.push(c);
                p
            }
            Arg::Ptr(p) => *p as u64,
        })
    }

    /// Runs the calls in their order in one call into C. The first call
    /// that fails stops the list, and `run` gives its error.
    pub fn run(&mut self) -> Result<()> {
        if self.list.is_empty() {
            return Ok(());
        }
        let mut done = 0usize;
        check(self.ui, unsafe { ztk_batch_run(self.ui, self.list.as_ptr(), self.list.len(), &mut done, self.res.as_mut_ptr(), self.res.len()) })
    }

    /// The count of the calls.
    pub fn calls(&self) -> usize {
        self.calls.len()
    }

    /// The count of the results.
    pub fn results(&self) -> usize {
        self.slots.len()
    }

    fn arg_word(&mut self, call: usize, arg: usize) -> &mut u64 {
        let start = self.calls[call];
        let end = self.calls.get(call + 1).copied().unwrap_or(self.list.len());
        let (_, n) = shape_of(self.list[start]).unwrap();
        assert!(arg < n && start + 1 + arg < end, "ztk: Prepared: no argument {arg} of call {call}");
        &mut self.list[start + 1 + arg]
    }

    /// Gives the argument `arg` of the call `call` a new value for the next
    /// runs, as `call` takes it.
    pub fn set(&mut self, call: usize, arg: usize, v: Arg) -> Result<()> {
        let w = self.word(&v)?;
        *self.arg_word(call, arg) = w;
        Ok(())
    }

    /// `set` with an int.
    pub fn set_int(&mut self, call: usize, arg: usize, v: i64) {
        *self.arg_word(call, arg) = v as u64;
    }

    /// `set` with a text.
    pub fn set_str(&mut self, call: usize, arg: usize, v: &str) -> Result<()> {
        self.set(call, arg, Arg::Str(v))
    }

    fn slot(&self, k: usize, want: Res) -> &[u64] {
        let (s, r) = self.slots[k];
        assert!(r == want, "ztk: Prepared: result {k} is {r:?}");
        &self.res[s..]
    }

    /// The result `k`, from 0, of the last run: an int.
    pub fn int(&self, k: usize) -> i64 {
        self.slot(k, Res::Int)[0] as i64
    }

    /// The result `k` of the last run: a float.
    pub fn float(&self, k: usize) -> f64 {
        f64::from_bits(self.slot(k, Res::Float)[0])
    }

    /// The result `k` of the last run: a bool.
    pub fn bool(&self, k: usize) -> bool {
        self.slot(k, Res::Bool)[0] != 0
    }

    /// The result `k` of the last run: a text, as a copy.
    pub fn text(&self, k: usize) -> String {
        let s = self.slot(k, Res::Text);
        if s[0] == 0 {
            return String::new();
        }
        let b = unsafe { std::slice::from_raw_parts(s[0] as *const u8, s[1] as usize) };
        String::from_utf8_lossy(b).into_owned()
    }
}
