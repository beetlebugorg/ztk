// Package ztk is the Go binding of ztk. The package tk (bindings/go/tk)
// has the same names as aliases, for code in the style of Tk:
// tk.FillBoth is ztk.FillBoth. The widgets, their options, the
// variables, and Pack, Grid, and Place go through the native C ABI of libztk (bindings/c/ztk.h);
// Eval and Command use the C API of Tcl and Tk, the same API as
// Tcl/Tk 8.6. The files *_gen.go have the widget types:
// tools/api-gen writes them from the Zig API (src/api/).
//
// The program links libztk from the SDK of the release, through
// pkg-config and the ztk.pc of the SDK (ztk#1854). The command
// cmd/ztk-sdk downloads the SDK with no ztk program and makes go find it:
//
//	go run github.com/beetlebugorg/ztk/bindings/go/cmd/ztk-sdk@latest install
//
// With the ztk program, `ztk sdk install` and `eval "$(ztk sdk env)"` do
// the same (docs/zig-api.md). With no SDK, go build stops with "Package
// ztk was not found". The headers of the C ABI are in include/, a copy
// that `zig build bindings` writes. The ztk.pc of a level of Tcl 9 (9.1,
// the default of libztk) defines ZTK_TCL9, the ABI of Tcl 9 (ztk#2368).
// With no pkg-config, the build tag tcl9 links the libraries of 9.0.
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package ztk

/*
#cgo !tcl9 pkg-config: ztk
#cgo tcl9,!windows LDFLAGS: -ltcl9.0 -ltcl9tk9.0
#cgo tcl9,windows LDFLAGS: -ltcl90 -ltcl9tk90
#cgo tcl9 CFLAGS: -DZTK_TCL9
#cgo CFLAGS: -DZTK_NO_DEPRECATED
#include <stdlib.h>
#include <stddef.h>
#include <stdint.h>
#ifdef ZTK_TCL9
typedef ptrdiff_t ztk_size;
#else
typedef int ztk_size;
#endif
typedef struct Tcl_Interp Tcl_Interp;
typedef struct Tcl_Obj Tcl_Obj;
typedef int (Tcl_ObjCmdProc)(void *cd, Tcl_Interp *in, int objc, Tcl_Obj *const objv[]);
extern void Tcl_FindExecutable(const char *argv0);
typedef struct ztk_ui ztk_ui;
extern ztk_ui *ztk_ui_of(Tcl_Interp *interp);
extern int ztk_allow_webview(ztk_ui *ui);
static void ztkAllowWebview(Tcl_Interp *in) { ztk_allow_webview(ztk_ui_of(in)); }
extern Tcl_Interp *Tcl_CreateInterp(void);
extern void Tcl_DeleteInterp(Tcl_Interp *in);
extern int Tcl_Init(Tcl_Interp *in);
extern int Tk_Init(Tcl_Interp *in);
extern void Tk_MainLoop(void);
extern Tcl_Obj *Tcl_NewStringObj(const char *s, ztk_size n);
extern Tcl_Obj *Tcl_NewListObj(ztk_size n, Tcl_Obj *const objv[]);
extern int Tcl_EvalObjEx(Tcl_Interp *in, Tcl_Obj *o, int flags);
extern Tcl_Obj *Tcl_GetObjResult(Tcl_Interp *in);
extern char *Tcl_GetStringFromObj(Tcl_Obj *o, ztk_size *n);
extern void *Tcl_CreateObjCommand(Tcl_Interp *in, const char *name, Tcl_ObjCmdProc *f, void *cd, void (*del)(void *));
// Tcl 9 has Tcl_GetString and Tcl_GetStringResult as macros only, so
// the binding calls the functions under them, which 8.6 has too.
static const char *ztk_string_result(Tcl_Interp *in) { return Tcl_GetStringFromObj(Tcl_GetObjResult(in), NULL); }
extern void Tcl_SetObjResult(Tcl_Interp *in, Tcl_Obj *o);

// The client data of a command of Go is a cgo.Handle, an integer: it
// crosses as uintptr_t, and only C holds it as a pointer.
extern void ztkGoCall(uintptr_t h);
extern void ztkGoFree(uintptr_t h);
static void ztk_go_free(void *cd) { ztkGoFree((uintptr_t)cd); }
static int ztk_go_cmd(void *cd, Tcl_Interp *in, int objc, Tcl_Obj *const objv[]) {
	ztkGoCall((uintptr_t)cd);
	return 0;
}
static void ztk_go_command(Tcl_Interp *in, const char *name, uintptr_t h) {
	Tcl_CreateObjCommand(in, name, ztk_go_cmd, (void *)h, ztk_go_free);
}
// A command of Go with arguments: the words go to ztkGoFn as C strings,
// which Tcl owns during the call.
extern int ztkGoFn(uintptr_t h, Tcl_Interp *in, int n, char **words);
static int ztk_go_fn(void *cd, Tcl_Interp *in, int objc, Tcl_Obj *const objv[]) {
	char *words[objc > 0 ? objc : 1];
	for (int i = 0; i < objc; i++) words[i] = Tcl_GetStringFromObj(objv[i], NULL);
	return ztkGoFn((uintptr_t)cd, in, objc, words);
}
static void ztk_go_function(Tcl_Interp *in, const char *name, uintptr_t h) {
	Tcl_CreateObjCommand(in, name, ztk_go_fn, (void *)h, ztk_go_free);
}
static void ztk_set_result(Tcl_Interp *in, const char *s, int n) {
	Tcl_SetObjResult(in, Tcl_NewStringObj(s, n));
}
// Runs one command: word i is the lens[i] bytes of buf after the words
// before it, one Tcl word with no substitution. Gives the text of the
// result in out and out_len, so that Go crosses into C one time.
// Tcl_EvalObjEx frees the list, which has no reference.
static int ztk_eval(Tcl_Interp *in, int n, const char *buf, const ztk_size *lens, const char **out, ztk_size *out_len) {
	Tcl_Obj *objs[n > 0 ? n : 1];
	for (int i = 0; i < n; i++) {
		objs[i] = Tcl_NewStringObj(buf, lens[i]);
		buf += lens[i];
	}
	int rc = Tcl_EvalObjEx(in, Tcl_NewListObj(n, objs), 0);
	*out = Tcl_GetStringFromObj(Tcl_GetObjResult(in), out_len);
	return rc;
}
*/
import "C"

import (
	"errors"
	"fmt"
	"os"
	"runtime"
	"runtime/cgo"
	"strconv"
	"strings"
	"sync/atomic"
	"unsafe"
)

// The main goroutine stays on the main thread of the process. libztk
// keeps the apps of each thread apart, so Run on another thread than New
// finds no main window and returns at once.
func init() { runtime.LockOSThread() }

// ErrDestroyed is the error of a call on a widget after Destroy.
var ErrDestroyed = errors.New("ztk: the widget was destroyed")

// ErrNoDisplay is the error of New with no display.
var ErrNoDisplay = errors.New("ztk: no display")

// Ptr gives a pointer to v, for a field of an options struct. A field
// of an enum type, such as Fill, needs no pointer: its empty value
// keeps the option as it is.
func Ptr[T any](v T) *T { return &v }

// A11y is what a screen reader says about a widget. A widget with text
// needs no name: the reader says its text.
type A11y struct {
	Name        *string
	Description *string
}

// Options are the options of New.
type Options struct {
	// Headless gives an app with no window on the screen, for tests.
	Headless bool
	// Webview turns on the web view (NewWebview), a capability of the
	// embedder: a page can reach the network and the files of its origin.
	Webview bool
}

// App is the app: one interpreter of Tcl with Tk. Most programs have one
// app, the default app of Init, and call the functions of the package,
// such as ztk.NewButton and ztk.Run. A program with more than one app
// calls the same methods on each *App.
type App struct {
	in *C.Tcl_Interp
	// a is the *C.ztk_ui of the app, which abi keeps.
	a unsafe.Pointer
	// sc holds the arguments of the calls into C (abi_gen.go).
	sc scratch
	// bat is &batch in a Batch (batch.go), and batErr its first error.
	bat    *batch
	batch  batch
	batErr error
	// prep is the Prepared that Prepare records (batch.go).
	prep *Prepared
	// The buffers of Eval, kept from call to call. Tk runs on one thread,
	// and C makes the words into Tcl objects before the command runs, so
	// an Eval in a callback of an Eval can take them.
	evalBuf  []byte
	evalLens []C.ztk_size
}

// UI is the old name of App.
//
// Deprecated: use App, or the functions of the package with Init.
type UI = App

var next atomic.Int64

// New makes the app. The app lives on the thread of the goroutine that
// calls New: New locks that goroutine to its thread, and Close unlocks
// it. Make each call of the app on that goroutine.
func New(o Options) (*App, error) {
	// The interpreter and the C commands of libztk belong to one thread.
	// A goroutine that is not locked can move to another thread between
	// two calls, where a Go command is not found (ztk#2408).
	runtime.LockOSThread()
	if o.Headless {
		os.Setenv("ZTK_HEADLESS", "1")
	}
	C.Tcl_FindExecutable(nil)
	in := C.Tcl_CreateInterp()
	u := &App{in: in}
	if C.Tcl_Init(in) != 0 || C.Tk_Init(in) != 0 {
		msg := C.GoString(C.ztk_string_result(in))
		C.Tcl_DeleteInterp(in)
		runtime.UnlockOSThread()
		return nil, fmt.Errorf("%w: %s", ErrNoDisplay, msg)
	}
	if o.Webview {
		C.ztkAllowWebview(in)
	}
	return u, nil
}

// Close frees the app.
func (u *App) Close() {
	C.Tcl_DeleteInterp(u.in)
	u.sc.release()
	u.batch.release()
	runtime.UnlockOSThread()
}

// Eval runs one Tcl command. Each word is one word of the command, with
// no substitution. It gives the result of the command.
func (u *App) Eval(words ...string) (string, error) {
	// The words go to C in one buffer of Go memory, with no copy in C
	// memory.
	lens := u.evalLens[:0]
	buf := u.evalBuf[:0]
	for _, w := range words {
		buf = append(buf, w...)
		lens = append(lens, C.ztk_size(len(w)))
	}
	buf = append(buf, 0)
	u.evalBuf, u.evalLens = buf, lens
	var lp *C.ztk_size
	if len(lens) > 0 {
		lp = &lens[0]
	}
	var out *C.char
	var outLen C.ztk_size
	rc := C.ztk_eval(u.in, C.int(len(words)), (*C.char)(unsafe.Pointer(&buf[0])), lp, &out, &outLen)
	res := C.GoStringN(out, C.int(outLen))
	if rc != 0 {
		if strings.HasPrefix(res, "bad window path name") || strings.HasPrefix(res, "invalid command name \".") {
			return "", ErrDestroyed
		}
		return "", errors.New(res)
	}
	return res, nil
}

// Interp gives the Tcl_Interp * of the app, for a library in another
// language, such as C or Rust, that adds its commands to the same
// interpreter (examples/polyglot). The app keeps the interpreter until
// Close.
func (u *App) Interp() unsafe.Pointer { return unsafe.Pointer(u.in) }

// Run runs the event loop until the main window closes.
func (u *App) Run() { C.Tk_MainLoop() }

// Update runs the pending events and draws the frame.
func (u *App) Update() error {
	_, err := u.Eval("update")
	return err
}

// Title sets the title of the main window.
func (u *App) Title(text string) error {
	_, err := u.Eval("wm", "title", ".", text)
	return err
}

// Root is the main window.
func (u *App) Root() Widget { return Widget{ui: u, Path: "."} }

// Window gives the widget of a path, such as the path that SceneCreate
// gives. The first call on it looks the path up.
func (u *App) Window(path string) Widget { return Widget{ui: u, Path: path} }

type callback struct {
	w Widget
	f func(Widget)
}

//export ztkGoCall
func ztkGoCall(h C.uintptr_t) {
	c := cgo.Handle(h).Value().(callback)
	c.f(c.w)
}

//export ztkGoFree
func ztkGoFree(h C.uintptr_t) { cgo.Handle(h).Delete() }

// Command adds the Tcl command name, which calls f with its arguments:
// the words after the name. The result of f is the result of the
// command, and an error of f is a Tcl error with its message. A script
// can then call Go:
//
//	u.Command("greet", func(args []string) (string, error) {
//		return "Hello, " + args[0], nil
//	})
//	u.Eval("eval", `label .l -text [greet World]`)
func (u *App) Command(name string, f func(args []string) (string, error)) {
	cn := C.CString(name)
	defer C.free(unsafe.Pointer(cn))
	C.ztk_go_function(u.in, cn, C.uintptr_t(cgo.NewHandle(f)))
}

//export ztkGoFn
func ztkGoFn(h C.uintptr_t, in *C.Tcl_Interp, n C.int, words **C.char) (rc C.int) {
	f := cgo.Handle(h).Value().(func([]string) (string, error))
	cw := unsafe.Slice(words, int(n))
	args := make([]string, 0, len(cw))
	for _, w := range cw[1:] {
		args = append(args, C.GoString(w))
	}
	// A panic of f becomes a Tcl error, so it does not cross C.
	defer func() {
		if p := recover(); p != nil {
			setResult(in, fmt.Sprint("panic: ", p))
			rc = 1
		}
	}()
	res, err := f(args)
	if err != nil {
		setResult(in, err.Error())
		return 1
	}
	setResult(in, res)
	return 0
}

func setResult(in *C.Tcl_Interp, s string) {
	cs := C.CString(s)
	defer C.free(unsafe.Pointer(cs))
	C.ztk_set_result(in, cs, C.int(len(s)))
}

// command makes a Tcl command that calls f, and gives its name.
func (u *App) command(w Widget, f func(Widget)) string {
	// Registered with no leading "::": libztcl before ztcl#1918 keys a C
	// command by the name as given, and finds "::a::b" by "a::b".
	name := fmt.Sprintf("ztk::go::cb%d", next.Add(1))
	cn := C.CString(name)
	defer C.free(unsafe.Pointer(cn))
	h := cgo.NewHandle(callback{w: w, f: f})
	C.ztk_go_command(u.in, cn, C.uintptr_t(h))
	return "::" + name
}

// Widget is a widget of any kind. Path is its Tk path name.
type Widget struct {
	ui   *App
	Path string
	// h is the handle of the widget from its maker, or 0: the handle of
	// Path then. A handle names one widget, so a call on a Widget after
	// its destroy gives ErrDestroyed, even when a new widget has its path.
	h uint64
}

// Get gives the value of an option, such as "text".
func (w Widget) Get(option string) (string, error) {
	return w.ui.Eval(w.Path, "cget", "-"+option)
}

// Exists tells if the widget is not destroyed.
func (w Widget) Exists() bool {
	r, err := w.ui.Eval("winfo", "exists", w.Path)
	return err == nil && r == "1"
}

// Accessible sets what a screen reader says about the widget.
func (w Widget) Accessible(a A11y) error {
	words := []string{"ztk::accessible", w.Path}
	words = appendString(words, "-name", a.Name)
	words = appendString(words, "-description", a.Description)
	_, err := w.ui.Eval(words...)
	return err
}

// Destroy destroys the widget and its children.
// Invoke runs the action of the widget as a click would: the command of
// a button. A disabled widget does nothing.
func (w Widget) Invoke() error {
	if !w.Exists() {
		return ErrDestroyed
	}
	_, err := w.ui.Eval(w.Path, "invoke")
	return err
}

func (w Widget) Destroy() error {
	if !w.Exists() {
		return ErrDestroyed
	}
	_, err := w.ui.Eval("destroy", w.Path)
	return err
}
func appendString(words []string, opt string, v *string) []string {
	if v == nil {
		return words
	}
	return append(words, opt, *v)
}

func appendInt(words []string, opt string, v *int) []string {
	if v == nil {
		return words
	}
	return append(words, opt, fmt.Sprint(*v))
}

func appendFloat(words []string, opt string, v *float64) []string {
	if v == nil {
		return words
	}
	return append(words, opt, strconv.FormatFloat(*v, 'g', -1, 64))
}

func appendBool(words []string, opt string, v *bool) []string {
	if v == nil {
		return words
	}
	if *v {
		return append(words, opt, "1")
	}
	return append(words, opt, "0")
}

var defaultApp *App

// Init makes the default app, which the functions of the package use,
// such as ztk.NewButton and ztk.Run.
func Init(o Options) error {
	if defaultApp != nil {
		return errors.New("ztk: Init was called before")
	}
	a, err := New(o)
	if err != nil {
		return err
	}
	defaultApp = a
	return nil
}

// Default gives the default app of Init. It panics before Init.
func Default() *App {
	if defaultApp == nil {
		panic("ztk: call ztk.Init first")
	}
	return defaultApp
}
