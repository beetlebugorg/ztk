// Package ztk is the Go binding of ztk. The package tk (bindings/go/tk)
// has the same names as aliases, for code in the style of Tk:
// tk.FillBoth is ztk.FillBoth. It calls the C API of Tcl and Tk
// in libztk, the same API as Tcl/Tk 8.6. The files *_gen.go have the
// widget types: tools/api-gen writes them from the Zig API (src/api/).
//
// Build libztk with `zig build libztk`, and give its folder to the
// linker: CGO_LDFLAGS="-L/path/to/zig-out/lib". The build tag tcl9
// gives the ABI of Tcl 9 (ztcl#1904).
//
// SPDX-License-Identifier: BSD-2-Clause
package ztk

/*
#cgo !tcl9 LDFLAGS: -ltcl8.6 -ltk8.6
#cgo tcl9 LDFLAGS: -ltcl9.0 -ltcl9tk9.0
#cgo tcl9 CFLAGS: -DZTK_TCL9
#include <stdlib.h>
#include <stddef.h>
#ifdef ZTK_TCL9
typedef ptrdiff_t ztk_size;
#else
typedef int ztk_size;
#endif
typedef struct Tcl_Interp Tcl_Interp;
typedef struct Tcl_Obj Tcl_Obj;
typedef int (Tcl_ObjCmdProc)(void *cd, Tcl_Interp *in, int objc, Tcl_Obj *const objv[]);
extern void Tcl_FindExecutable(const char *argv0);
extern Tcl_Interp *Tcl_CreateInterp(void);
extern void Tcl_DeleteInterp(Tcl_Interp *in);
extern int Tcl_Init(Tcl_Interp *in);
extern int Tk_Init(Tcl_Interp *in);
extern void Tk_MainLoop(void);
extern Tcl_Obj *Tcl_NewStringObj(const char *s, ztk_size n);
extern Tcl_Obj *Tcl_NewListObj(ztk_size n, Tcl_Obj *const objv[]);
extern int Tcl_EvalObjEx(Tcl_Interp *in, Tcl_Obj *o, int flags);
extern const char *Tcl_GetStringResult(Tcl_Interp *in);
extern void *Tcl_CreateObjCommand(Tcl_Interp *in, const char *name, Tcl_ObjCmdProc *f, void *cd, void (*del)(void *));
extern char *Tcl_GetString(Tcl_Obj *o);
extern void Tcl_SetObjResult(Tcl_Interp *in, Tcl_Obj *o);

extern void ztkGoCall(void *cd);
extern void ztkGoFree(void *cd);
static int ztk_go_cmd(void *cd, Tcl_Interp *in, int objc, Tcl_Obj *const objv[]) {
	ztkGoCall(cd);
	return 0;
}
static void ztk_go_command(Tcl_Interp *in, const char *name, void *cd) {
	Tcl_CreateObjCommand(in, name, ztk_go_cmd, cd, ztkGoFree);
}
// A command of Go with arguments: the words go to ztkGoFn as C strings,
// which Tcl owns during the call.
extern int ztkGoFn(void *cd, Tcl_Interp *in, int n, char **words);
static int ztk_go_fn(void *cd, Tcl_Interp *in, int objc, Tcl_Obj *const objv[]) {
	char *words[objc > 0 ? objc : 1];
	for (int i = 0; i < objc; i++) words[i] = Tcl_GetString(objv[i]);
	return ztkGoFn(cd, in, objc, words);
}
static void ztk_go_function(Tcl_Interp *in, const char *name, void *cd) {
	Tcl_CreateObjCommand(in, name, ztk_go_fn, cd, ztkGoFree);
}
static void ztk_set_result(Tcl_Interp *in, const char *s, int n) {
	Tcl_SetObjResult(in, Tcl_NewStringObj(s, n));
}
// Runs one command: each word is one Tcl word, with no substitution.
// Tcl_EvalObjEx frees the list, which has no reference.
static int ztk_eval(Tcl_Interp *in, int n, char **words) {
	Tcl_Obj *objs[n > 0 ? n : 1];
	for (int i = 0; i < n; i++) objs[i] = Tcl_NewStringObj(words[i], -1);
	return Tcl_EvalObjEx(in, Tcl_NewListObj(n, objs), 0);
}
*/
import "C"

import (
	"errors"
	"fmt"
	"os"
	"runtime/cgo"
	"strconv"
	"strings"
	"sync/atomic"
	"unsafe"
)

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
}

// UI is the app: one interpreter of Tcl with Tk.
type UI struct {
	in *C.Tcl_Interp
}

var next atomic.Int64

// New makes the app.
func New(o Options) (*UI, error) {
	if o.Headless {
		os.Setenv("ZTK_HEADLESS", "1")
	}
	C.Tcl_FindExecutable(nil)
	in := C.Tcl_CreateInterp()
	u := &UI{in: in}
	if C.Tcl_Init(in) != 0 || C.Tk_Init(in) != 0 {
		msg := C.GoString(C.Tcl_GetStringResult(in))
		C.Tcl_DeleteInterp(in)
		return nil, fmt.Errorf("%w: %s", ErrNoDisplay, msg)
	}
	return u, nil
}

// Close frees the app.
func (u *UI) Close() { C.Tcl_DeleteInterp(u.in) }

// Eval runs one Tcl command. Each word is one word of the command, with
// no substitution. It gives the result of the command.
func (u *UI) Eval(words ...string) (string, error) {
	cw := make([]*C.char, len(words))
	for i, w := range words {
		cw[i] = C.CString(w)
	}
	defer func() {
		for _, p := range cw {
			C.free(unsafe.Pointer(p))
		}
	}()
	var p **C.char
	if len(cw) > 0 {
		p = &cw[0]
	}
	rc := C.ztk_eval(u.in, C.int(len(cw)), p)
	res := C.GoString(C.Tcl_GetStringResult(u.in))
	if rc != 0 {
		if strings.HasPrefix(res, "bad window path name") || strings.HasPrefix(res, "invalid command name \".") {
			return "", ErrDestroyed
		}
		return "", errors.New(res)
	}
	return res, nil
}

// Run runs the event loop until the main window closes.
func (u *UI) Run() { C.Tk_MainLoop() }

// Update runs the pending events and draws the frame.
func (u *UI) Update() error {
	_, err := u.Eval("update")
	return err
}

// Title sets the title of the main window.
func (u *UI) Title(text string) error {
	_, err := u.Eval("wm", "title", ".", text)
	return err
}

// Var is a Tcl variable that holds the value of a widget, such as the
// text of an entry (TextVariable) or the state of a checkbutton
// (Variable). Each widget with the variable shows it, and a change in
// a widget changes it. A bool is "1" or "0" in Tcl.
type Var[T string | bool | int | float64] struct {
	ui *UI
	// Name is the full name of the Tcl variable.
	Name string
}

var nextVar atomic.Int64

// NewVar makes a variable with the value initial.
func NewVar[T string | bool | int | float64](u *UI, initial T) (*Var[T], error) {
	n := nextVar.Add(1)
	if _, err := u.Eval("namespace", "eval", "::ztk::api", ""); err != nil {
		return nil, err
	}
	v := &Var[T]{ui: u, Name: fmt.Sprintf("::ztk::api::v%d", n)}
	return v, v.Set(initial)
}

// Get gives the value.
func (v *Var[T]) Get() (T, error) {
	var x T
	s, err := v.ui.Eval("set", v.Name)
	if err != nil {
		return x, err
	}
	switch p := any(&x).(type) {
	case *string:
		*p = s
	case *bool:
		*p = s != "" && s != "0"
	case *int:
		*p, err = strconv.Atoi(s)
	case *float64:
		*p, err = strconv.ParseFloat(s, 64)
	}
	return x, err
}

// Set sets the value: each widget with the variable shows it.
func (v *Var[T]) Set(x T) error {
	var s string
	switch y := any(x).(type) {
	case string:
		s = y
	case bool:
		s = "0"
		if y {
			s = "1"
		}
	case int:
		s = strconv.Itoa(y)
	case float64:
		s = strconv.FormatFloat(y, 'g', -1, 64)
	}
	_, err := v.ui.Eval("set", v.Name, s)
	return err
}

// Root is the main window.
func (u *UI) Root() Widget { return Widget{ui: u, Path: "."} }

func (u *UI) make(class string, parent Widget) (Widget, error) {
	n := next.Add(1)
	path := fmt.Sprintf("%s.w%d", strings.TrimSuffix(parent.Path, "."), n)
	if _, err := u.Eval(class, path); err != nil {
		return Widget{}, err
	}
	return Widget{ui: u, Path: path}, nil
}

type callback struct {
	w Widget
	f func(Widget)
}

//export ztkGoCall
func ztkGoCall(cd unsafe.Pointer) {
	c := cgo.Handle(cd).Value().(callback)
	c.f(c.w)
}

//export ztkGoFree
func ztkGoFree(cd unsafe.Pointer) { cgo.Handle(cd).Delete() }

// Command adds the Tcl command name, which calls f with its arguments:
// the words after the name. The result of f is the result of the
// command, and an error of f is a Tcl error with its message. A script
// can then call Go:
//
//	u.Command("greet", func(args []string) (string, error) {
//		return "Hello, " + args[0], nil
//	})
//	u.Eval("eval", `label .l -text [greet World]`)
func (u *UI) Command(name string, f func(args []string) (string, error)) {
	cn := C.CString(name)
	defer C.free(unsafe.Pointer(cn))
	C.ztk_go_function(u.in, cn, unsafe.Pointer(cgo.NewHandle(f)))
}

//export ztkGoFn
func ztkGoFn(cd unsafe.Pointer, in *C.Tcl_Interp, n C.int, words **C.char) (rc C.int) {
	f := cgo.Handle(cd).Value().(func([]string) (string, error))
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
func (u *UI) command(w Widget, f func(Widget)) string {
	// Registered with no leading "::": libztcl before ztcl#1918 keys a C
	// command by the name as given, and finds "::a::b" by "a::b".
	name := fmt.Sprintf("ztk::go::cb%d", next.Add(1))
	cn := C.CString(name)
	defer C.free(unsafe.Pointer(cn))
	h := cgo.NewHandle(callback{w: w, f: f})
	C.ztk_go_command(u.in, cn, unsafe.Pointer(h))
	return "::" + name
}

// Widget is a widget of any kind. Path is its Tk path name.
type Widget struct {
	ui   *UI
	Path string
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

func (w Widget) configure(words []string) error {
	if len(words) == 0 {
		return nil
	}
	_, err := w.ui.Eval(append([]string{w.Path, "configure"}, words...)...)
	return err
}

// Pack are the options of Widget.Pack. A nil or empty field keeps the
// default.
type Pack struct {
	Side   Side
	Fill   Fill
	Expand *bool
	Padx   *int
	Pady   *int
}

// Pack packs the widget in its parent.
func (w Widget) Pack(o Pack) error {
	words := []string{"pack", w.Path}
	if o.Side != "" {
		words = append(words, "-side", string(o.Side))
	}
	if o.Fill != "" {
		words = append(words, "-fill", string(o.Fill))
	}
	words = appendBool(words, "-expand", o.Expand)
	words = appendInt(words, "-padx", o.Padx)
	words = appendInt(words, "-pady", o.Pady)
	_, err := w.ui.Eval(words...)
	return err
}

// Grid are the options of Widget.Grid. A nil field keeps the default.
type Grid struct {
	Row    *int
	Column *int
	Sticky *string
}

// Grid puts the widget in the grid of its parent.
func (w Widget) Grid(o Grid) error {
	words := []string{"grid", w.Path}
	words = appendInt(words, "-row", o.Row)
	words = appendInt(words, "-column", o.Column)
	words = appendString(words, "-sticky", o.Sticky)
	_, err := w.ui.Eval(words...)
	return err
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
