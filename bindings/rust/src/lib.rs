//! The Rust binding of ztk. The widgets, their options, and the
//! variables, and `pack`, `grid`, and `place` go through the native C ABI
//! of libztk (bindings/c/ztk.h); `eval` and `command` use the C API of Tcl
//! and Tk, the same API as Tcl/Tk 8.6. `widgets/` has the widget types and
//! `enums.rs` the enums: tools/api-gen writes them from the Zig API
//! (src/api/).
//!
//! The program links libztk from the kit of the release: `ztk sdk
//! install` downloads it, and build.rs finds it (docs/zig-api.md). The
//! ABI of Tcl follows the level of the libraries of libztk: Tcl 9.1 by
//! default, or 8.6 (ztk#2368, build.rs). The feature `tcl9` gives 9.0.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::fmt;
use std::sync::atomic::{AtomicU64, Ordering};

mod abi_gen;
mod batch;
#[doc(hidden)]
pub mod batch_gen;
mod calls;
mod enums;
mod listbox;
mod menu;
mod text;
mod widgets;
pub use listbox::Index;
pub use abi_gen::Code;
pub use batch::{ops, Arg, Prepared, Res};
pub use calls::*;
pub use enums::*;
pub use widgets::*;

/// Each name of the crate as an alias, for code in the style of Tk:
/// `tk::Fill::Both` is `ztk::Fill::Both`.
pub mod tk {
    pub use crate::{A11y, Error, Grid, GridLine, Index, Options, Pack, Place, Result, Ztk, Widget};
    pub use crate::enums::*;
    pub use crate::widgets::*;
}

#[cfg(not(ztk_tcl9))]
type TclSize = c_int;
#[cfg(ztk_tcl9)]
type TclSize = isize;

#[repr(C)]
struct TclInterp {
    _p: [u8; 0],
}
#[repr(C)]
struct TclObj {
    _p: [u8; 0],
}
type ObjCmdProc = extern "C" fn(*mut c_void, *mut TclInterp, c_int, *const *mut TclObj) -> c_int;

extern "C" {
    fn Tcl_FindExecutable(argv0: *const c_char);
    fn Tcl_CreateInterp() -> *mut TclInterp;
    fn Tcl_DeleteInterp(i: *mut TclInterp);
    fn Tcl_Init(i: *mut TclInterp) -> c_int;
    fn Tcl_NewStringObj(s: *const c_char, n: TclSize) -> *mut TclObj;
    fn Tcl_NewListObj(n: TclSize, v: *const *mut TclObj) -> *mut TclObj;
    fn Tcl_EvalObjEx(i: *mut TclInterp, o: *mut TclObj, flags: c_int) -> c_int;
    // Tcl 9 has Tcl_GetString and Tcl_GetStringResult as macros only, so
    // the crate calls the functions under them, which 8.6 has too.
    fn Tcl_GetObjResult(i: *mut TclInterp) -> *mut TclObj;
    fn Tcl_GetStringFromObj(o: *mut TclObj, n: *mut TclSize) -> *const c_char;
    fn Tcl_SetObjResult(i: *mut TclInterp, o: *mut TclObj);
    fn Tcl_CreateObjCommand(i: *mut TclInterp, name: *const c_char, f: ObjCmdProc, cd: *mut c_void, del: extern "C" fn(*mut c_void)) -> *mut c_void;
}

extern "C" {
    fn Tk_Init(i: *mut TclInterp) -> c_int;
    fn Tk_MainLoop();
}

/// An error of a call.
#[derive(Debug, Clone, PartialEq)]
pub enum Error {
    /// Tk refused the call, with its message.
    Refused(String),
    /// A call on a widget after `destroy`.
    Destroyed,
    /// No display for the app.
    NoDisplay(String),
    /// A native call refused, with its code.
    Native(Code),
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Refused(m) => write!(f, "ztk: {m}"),
            Error::Destroyed => write!(f, "ztk: the widget was destroyed"),
            Error::NoDisplay(m) => write!(f, "ztk: no display: {m}"),
            Error::Native(c) => write!(f, "ztk: {c:?}"),
        }
    }
}

impl std::error::Error for Error {}

pub type Result<T> = std::result::Result<T, Error>;

/// What a screen reader says about a widget. A widget with text needs no
/// name: the reader says its text.
#[derive(Default, Clone, Debug)]
pub struct A11y {
    pub name: Option<String>,
    pub description: Option<String>,
}

/// The options of `Ztk::new`.
#[derive(Default, Clone, Debug)]
pub struct Options {
    /// An app with no window on the screen, for tests.
    pub headless: bool,
    /// Turns on the web view (`ztk.webview`), a capability of the
    /// embedder: a page can reach the network and the files of its origin.
    pub webview: bool,
}

/// The app: one interpreter of Tcl with Tk. A program names it `ztk`:
/// `let ztk = Ztk::new(Options::default())?;`.
pub struct Ztk {
    interp: *mut TclInterp,
}

/// The old name of `Ztk`.
#[deprecated(note = "use Ztk")]
pub type Ui = Ztk;

static NEXT: AtomicU64 = AtomicU64::new(0);

fn next() -> u64 {
    NEXT.fetch_add(1, Ordering::Relaxed) + 1
}

fn cstr(s: &str) -> CString {
    CString::new(s.replace('\0', "")).unwrap()
}

fn result(i: *mut TclInterp) -> String {
    unsafe { CStr::from_ptr(Tcl_GetStringFromObj(Tcl_GetObjResult(i), std::ptr::null_mut())) }.to_string_lossy().into_owned()
}

fn eval(i: *mut TclInterp, words: &[&str]) -> Result<String> {
    let objs: Vec<*mut TclObj> = words
        .iter()
        .map(|w| {
            let c = cstr(w);
            unsafe { Tcl_NewStringObj(c.as_ptr(), -1) }
        })
        .collect();
    // Tcl_EvalObjEx frees the list, which has no reference.
    let rc = unsafe { Tcl_EvalObjEx(i, Tcl_NewListObj(objs.len() as TclSize, objs.as_ptr()), 0) };
    let r = result(i);
    if rc == 0 {
        Ok(r)
    } else if r.starts_with("bad window path name") || r.starts_with("invalid command name \".") {
        Err(Error::Destroyed)
    } else {
        Err(Error::Refused(r))
    }
}

impl Ztk {
    /// Makes the app.
    pub fn new(o: Options) -> Result<Ztk> {
        if o.headless {
            std::env::set_var("ZTK_HEADLESS", "1");
        }
        unsafe { Tcl_FindExecutable(std::ptr::null()) };
        let interp = unsafe { Tcl_CreateInterp() };
        if unsafe { Tcl_Init(interp) } != 0 || unsafe { Tk_Init(interp) } != 0 {
            let m = result(interp);
            unsafe { Tcl_DeleteInterp(interp) };
            return Err(Error::NoDisplay(m));
        }
        if o.webview {
            abi_gen::allow_webview(interp);
        }
        Ok(Ztk { interp })
    }

    /// The app of an interpreter that another part of the program made,
    /// such as a Go program that gives its interpreter to a Rust library
    /// (examples/polyglot). The app does not delete the interpreter: the
    /// part that made it does.
    ///
    /// # Safety
    ///
    /// `interp` is a `Tcl_Interp *` of libztk with Tk, and it lives as long as
    /// the app and each command and widget that the app makes.
    pub unsafe fn from_interp(interp: *mut c_void) -> std::mem::ManuallyDrop<Ztk> {
        std::mem::ManuallyDrop::new(Ztk { interp: interp as *mut TclInterp })
    }

    /// The `Tcl_Interp *` of the app, for a library in another language
    /// that adds its commands to the same interpreter.
    pub fn interp(&self) -> *mut c_void {
        self.interp as *mut c_void
    }

    /// Runs one Tcl command. Each word is one word of the command, with no
    /// substitution. Gives the result of the command.
    pub fn eval(&self, words: &[&str]) -> Result<String> {
        eval(self.interp, words)
    }

    /// Adds the Tcl command `name`, which calls `f` with its arguments:
    /// the words after the name. The result of `f` is the result of the
    /// command, and an `Err` is a Tcl error with its message. A panic of
    /// `f` is a Tcl error too.
    pub fn command<F>(&self, name: &str, f: F)
    where
        F: FnMut(&[String]) -> std::result::Result<String, String> + 'static,
    {
        let c = cstr(name);
        let b: Box<Fn> = Box::new(Box::new(f));
        unsafe { Tcl_CreateObjCommand(self.interp, c.as_ptr(), call_fn, Box::into_raw(b) as *mut c_void, free_fn) };
    }

    /// Runs the event loop until the main window closes.
    pub fn run(&self) {
        unsafe { Tk_MainLoop() }
    }

    /// Runs the pending events and draws the frame.
    pub fn update(&self) -> Result<()> {
        self.eval(&["update"]).map(|_| ())
    }

    /// Sets the title of the main window.
    pub fn title(&self, text: &str) -> Result<()> {
        self.eval(&["wm", "title", ".", text]).map(|_| ())
    }

    /// The main window.
    pub fn root(&self) -> Widget {
        Widget { interp: self.interp, ui: abi_gen::ui_of(self.interp), h: 0, path: ".".into() }
    }

    /// The widget of a path, such as the path that `scene_create` gives.
    /// The first call on it looks the path up.
    pub fn window(&self, path: &str) -> Widget {
        Widget { interp: self.interp, ui: abi_gen::ui_of(self.interp), h: 0, path: path.into() }
    }

}

/// The command of a widget, such as the `command` of a button: a closure
/// that gets the widget.
pub type Command = Box<dyn FnMut(&Widget)>;

/// A function of `xscrollcommand` or `yscrollcommand`: the widget and the
/// part of its content that it shows, as fractions from 0 to 1.
pub type ScrollCommand = Box<dyn FnMut(&Widget, f64, f64)>;

/// A function of the `command` of a scrollbar: the scrollbar and what it
/// asks of the widget that it scrolls.
pub type ViewCommand = Box<dyn FnMut(&Widget, &View)>;

/// A function of an option with text, such as `exitcommand`.
pub type DataCommand = Box<dyn FnMut(&Widget, &str)>;

/// A function of `validatecommand`: true takes the change. Tk does not
/// read the result of `invalidcommand`.
pub type ValidateCommand = Box<dyn FnMut(&Widget, &Validate) -> bool>;

/// A function of `bind`: the widget and the event.
pub type EventCommand = Box<dyn FnMut(&Widget, &Event)>;

/// The event of a binding (the `%` fields of Tk). A field that the kind
/// of event does not have is 0 or empty.
#[derive(Debug, Clone, Default)]
pub struct Event {
    /// The place of the pointer in the widget (%x %y).
    pub x: i32,
    pub y: i32,
    /// The place of the pointer on the screen (%X %Y).
    pub x_root: i32,
    pub y_root: i32,
    /// The mouse button of a press or a release (%b).
    pub button: i32,
    /// The name of the key, such as "Return" (%K).
    pub keysym: String,
    /// The text of the key (%A).
    pub char: String,
    /// The turn of the mouse wheel (%D).
    pub delta: f64,
    /// The size of the widget in a Configure event (%w %h).
    pub width: i32,
    pub height: i32,
    /// The mask of the modifier keys and buttons (%s).
    pub state: i32,
    /// The data of a virtual event (%d).
    pub data: String,
}

/// The event of the `command` of a scrollbar. `Moveto` puts `fraction`
/// of the content at the top or the left of the view; `Scroll` moves the
/// view by `number` steps of `what`, back when negative. The
/// `xview_moveto` and `xview_scroll` calls (or `yview`) of the scrolled
/// widget take them.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct View {
    pub action: ViewAction,
    pub fraction: f64,
    pub number: i32,
    pub what: ScrollUnit,
}

/// The event of a validation (the `%` fields of Tk).
#[derive(Debug, Clone)]
pub struct Validate {
    /// 1 for an insert, 0 for a delete, -1 for another validation (%d).
    pub action: i32,
    /// The index of the change, or -1 (%i).
    pub index: i32,
    /// The text after the change (%P).
    pub new: String,
    /// The text before the change (%s).
    pub old: String,
    /// The text of the insert or delete (%S).
    pub change: String,
    /// key, focusin, focusout, or forced (%V).
    pub reason: String,
}

/// A value that a `Var` holds. A bool is "1" or "0" in Tcl.
pub trait VarValue: Sized {
    fn to_tcl(&self) -> String;
    fn from_tcl(s: &str) -> Result<Self>;
}

impl VarValue for String {
    fn to_tcl(&self) -> String {
        self.clone()
    }
    fn from_tcl(s: &str) -> Result<Self> {
        Ok(s.to_string())
    }
}

impl VarValue for bool {
    fn to_tcl(&self) -> String {
        if *self { "1".into() } else { "0".into() }
    }
    fn from_tcl(s: &str) -> Result<Self> {
        Ok(!s.is_empty() && s != "0")
    }
}

impl VarValue for i64 {
    fn to_tcl(&self) -> String {
        self.to_string()
    }
    fn from_tcl(s: &str) -> Result<Self> {
        s.parse().map_err(|_| Error::Refused(format!("expected integer but got \"{s}\"")))
    }
}

impl VarValue for f64 {
    fn to_tcl(&self) -> String {
        self.to_string()
    }
    fn from_tcl(s: &str) -> Result<Self> {
        s.parse().map_err(|_| Error::Refused(format!("expected floating-point number but got \"{s}\"")))
    }
}

/// A variable that holds the value of a widget, such as the text of an
/// entry (`textvariable`) or the state of a checkbutton (`variable`).
/// Each widget with the variable shows it, and a change in a widget
/// changes it. It is a `ztk_var` of the C ABI.
#[derive(Clone, Debug)]
pub struct Var<T> {
    interp: *mut TclInterp,
    pub(crate) h: u64,
    /// The full name of the Tcl variable, for `eval`.
    pub name: String,
    _t: std::marker::PhantomData<T>,
}

impl<T: VarValue> Var<T> {
    /// The value (`ztk_var_get`).
    pub fn get(&self) -> Result<T> {
        T::from_tcl(&abi_gen::var_get(self.interp, self.h)?)
    }

    /// Sets the value: each widget with the variable shows it (`ztk_var_set`).
    pub fn set(&self, x: T) -> Result<()> {
        abi_gen::var_set(self.interp, self.h, &x.to_tcl())
    }

    /// Calls `f` after each write of the variable, by a widget or by `set`
    /// (`ztk_var_watch`), and gives the id of the watch for `unwatch`.
    pub fn watch(&self, f: Command) -> Result<String> {
        abi_gen::var_watch(self.interp, self.h, f)
    }

    /// Ends the watch `id` of `watch`, and frees its callback
    /// (`ztk_var_unwatch`).
    pub fn unwatch(&self, id: &str) -> Result<()> {
        abi_gen::var_unwatch(self.interp, self.h, id)
    }
}

impl Ztk {
    /// Makes a variable with the value `initial` (`ztk_var_new`).
    pub fn variable<T: VarValue>(&self, initial: T) -> Result<Var<T>> {
        let h = abi_gen::var_new(self.interp, &initial.to_tcl())?;
        Ok(Var { interp: self.interp, h, name: format!("::ztk::abi::v{h}"), _t: std::marker::PhantomData })
    }
}

impl Drop for Ztk {
    fn drop(&mut self) {
        unsafe { Tcl_DeleteInterp(self.interp) };
    }
}

type Fn = Box<dyn FnMut(&[String]) -> std::result::Result<String, String>>;

fn set_result(i: *mut TclInterp, s: &str) {
    unsafe { Tcl_SetObjResult(i, Tcl_NewStringObj(s.as_ptr() as *const c_char, s.len() as TclSize)) };
}

extern "C" fn call_fn(cd: *mut c_void, i: *mut TclInterp, objc: c_int, objv: *const *mut TclObj) -> c_int {
    let f = unsafe { &mut *(cd as *mut Fn) };
    let args: Vec<String> = (1..objc as usize)
        .map(|k| unsafe { CStr::from_ptr(Tcl_GetStringFromObj(*objv.add(k), std::ptr::null_mut())) }.to_string_lossy().into_owned())
        .collect();
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| f(&args))) {
        Ok(Ok(r)) => {
            set_result(i, &r);
            0
        }
        Ok(Err(m)) => {
            set_result(i, &m);
            1
        }
        Err(_) => {
            set_result(i, "panic in a Rust command");
            1
        }
    }
}

extern "C" fn free_fn(cd: *mut c_void) {
    drop(unsafe { Box::from_raw(cd as *mut Fn) });
}

/// A callback of Rust, with its widget.
#[allow(dead_code)]
struct Cb {
    w: Widget,
    f: Box<dyn FnMut(&Widget)>,
}

#[allow(dead_code)]
extern "C" fn call(cd: *mut c_void, _: *mut TclInterp, _: c_int, _: *const *mut TclObj) -> c_int {
    let cb = unsafe { &mut *(cd as *mut Cb) };
    (cb.f)(&cb.w);
    0
}

#[allow(dead_code)]
extern "C" fn free(cd: *mut c_void) {
    drop(unsafe { Box::from_raw(cd as *mut Cb) });
}

/// A widget of any kind. `path` is its Tk path name.
#[derive(Clone, Debug)]
pub struct Widget {
    interp: *mut TclInterp,
    // The app of the C ABI and the handle of the widget, kept from its
    // maker, so a call looks up neither. The handle of the main window is
    // 0: a call looks it up by its path.
    ui: *mut abi_gen::ZtkUi,
    h: u64,
    pub path: String,
}

/// The words of the options of a command.
#[derive(Default)]
struct Words(Vec<String>);

impl Words {
    fn str(&mut self, opt: &str, v: &Option<String>) {
        if let Some(v) = v {
            self.0.push(opt.into());
            self.0.push(v.clone());
        }
    }

}

impl Widget {
    fn eval(&self, words: &[&str]) -> Result<String> {
        eval(self.interp, words)
    }

    fn run(&self, head: &[&str], words: Words) -> Result<()> {
        let mut all: Vec<&str> = head.to_vec();
        all.extend(words.0.iter().map(String::as_str));
        self.eval(&all).map(|_| ())
    }

    /// A Tcl command that calls `f`. The first widget with a command
    /// option (Button) uses it.
    #[allow(dead_code)]
    fn command(&self, f: Box<dyn FnMut(&Widget)>) -> String {
        // Registered with no leading "::": libztcl before ztcl#1918 keys
        // a C command by the name as given, and finds "::a::b" by "a::b".
        let name = format!("ztk::rust::cb{}", next());
        let c = cstr(&name);
        let cb = Box::into_raw(Box::new(Cb { w: self.clone(), f }));
        unsafe { Tcl_CreateObjCommand(self.interp, c.as_ptr(), call, cb as *mut c_void, free) };
        format!("::{name}")
    }

    /// The value of an option, such as "text".
    pub fn get(&self, option: &str) -> Result<String> {
        self.eval(&[&self.path, "cget", &format!("-{option}")])
    }

    /// Tells if the widget is not destroyed.
    pub fn exists(&self) -> bool {
        self.eval(&["winfo", "exists", &self.path]).is_ok_and(|r| r == "1")
    }

    /// Sets what a screen reader says about the widget.
    pub fn accessible(&self, a: &A11y) -> Result<()> {
        let mut w = Words::default();
        w.str("-name", &a.name);
        w.str("-description", &a.description);
        self.run(&["ztk::accessible", &self.path], w)
    }

    /// Destroys the widget and its children.
    /// Runs the action of the widget as a click would: the command of a
    /// button. A disabled widget does nothing.
    pub fn invoke(&self) -> Result<()> {
        if !self.exists() {
            return Err(Error::Destroyed);
        }
        self.eval(&[&self.path, "invoke"]).map(|_| ())
    }

    pub fn destroy(&self) -> Result<()> {
        if !self.exists() {
            return Err(Error::Destroyed);
        }
        self.eval(&["destroy", &self.path]).map(|_| ())
    }
}
