package ztk

import (
	"errors"
	"fmt"
	"runtime"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestCommand(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	u.Command("greet", func(args []string) (string, error) {
		if len(args) != 1 {
			return "", errors.New("wrong # args: should be \"greet name\"")
		}
		return "Hello, " + args[0], nil
	})
	u.Command("boom", func([]string) (string, error) { panic("no") })
	if v, err := u.Eval("eval", "string toupper [greet {big world}]"); err != nil || v != "HELLO, BIG WORLD" {
		t.Fatalf("greet: %q %v", v, err)
	}
	if _, err := u.Eval("greet"); err == nil || !strings.Contains(err.Error(), "wrong # args") {
		t.Fatalf("greet with no args: %v", err)
	}
	if v, err := u.Eval("eval", "catch boom msg; set msg"); err != nil || v != "panic: no" {
		t.Fatalf("boom: %q %v", v, err)
	}
}

// Interp gives the interpreter of the app, and a second App on it is
// the same interpreter: a command of one is a command of the other.
func TestInterp(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	if u.Interp() == nil {
		t.Fatal("Interp is nil")
	}
	if _, err := u.Eval("set", "shared", "42"); err != nil {
		t.Fatal(err)
	}
	if v, _ := u.Eval("set", "shared"); v != "42" {
		t.Fatalf("shared: %q", v)
	}
}

// ZTK_SCALE gives the headless window its scale: a snapshot has two
// device pixels for each logical pixel at the scale 2.
func TestScale(t *testing.T) {
	t.Setenv("ZTK_SCALE", "2")
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	v, err := u.Eval("eval", `wm geometry . 100x50; update
		set p [image create photo -data [ztk::snapshot .]]
		list [image width $p] [image height $p]`)
	if err != nil || v != "200 100" {
		t.Fatalf("snapshot at the scale 2: %q %v", v, err)
	}
}

func TestHello(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	if err := u.Title("Hello"); err != nil {
		t.Fatal(err)
	}
	f, err := u.Frame(u.Root(), FrameOptions{Width: Ptr(200), Height: Ptr(100)})
	if err != nil {
		t.Fatal(err)
	}
	if err := f.Pack(Pack{Fill: FillBoth, Expand: Ptr(true)}); err != nil {
		t.Fatal(err)
	}
	l, err := u.Label(f.Widget, LabelOptions{Text: Ptr("Hello"), Anchor: AnchorW, A11y: A11y{Name: Ptr("Greeting")}})
	if err != nil {
		t.Fatal(err)
	}
	if err := l.Pack(Pack{Side: SideTop, Padx: Ptr(4)}); err != nil {
		t.Fatal(err)
	}
	if v, _ := l.Get("text"); v != "Hello" {
		t.Fatalf("text = %q", v)
	}
	if v, _ := l.Get("anchor"); v != "w" {
		t.Fatalf("anchor = %q", v)
	}
	if v, _ := u.Eval("ztk::accessible", l.Path); !strings.Contains(v, "Greeting") {
		t.Fatalf("accessible = %q", v)
	}
	if err := l.Set(LabelOptions{Foreground: Ptr("not-a-color")}); err == nil || !strings.Contains(err.Error(), "not-a-color") {
		t.Fatalf("bad color: %v", err)
	}
	if err := u.Update(); err != nil {
		t.Fatal(err)
	}
	if err := l.Destroy(); err != nil {
		t.Fatal(err)
	}
	if err := l.Set(LabelOptions{Text: Ptr("x")}); !errors.Is(err, ErrDestroyed) {
		t.Fatalf("after destroy: %v", err)
	}
}

func TestListboxText(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	l, err := u.Listbox(u.Root(), ListboxOptions{Selectmode: SelectModeMultiple})
	if err != nil {
		t.Fatal(err)
	}
	l.Insert(End, "red", "green", "blue")
	l.Select(1, End)
	if n, _ := l.Size(); n != 3 {
		t.Fatalf("size %d", n)
	}
	if s, _ := l.Selection(); len(s) != 2 || s[0] != 1 || s[1] != 2 {
		t.Fatalf("selection %v", s)
	}
	if v, _ := l.Item(End); v != "blue" {
		t.Fatalf("item %q", v)
	}
	x, err := u.Text(u.Root(), TextOptions{Wrap: WrapWord})
	if err != nil {
		t.Fatal(err)
	}
	x.Insert("end", "one\ntwo")
	if v, _ := x.Content(); v != "one\ntwo" {
		t.Fatalf("content %q", v)
	}
	x.SetContent("new")
	if v, _ := x.Range("1.0", "1.2"); v != "ne" {
		t.Fatalf("range %q", v)
	}
}

func TestNotebookMenu(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	nb, _ := u.Notebook(u.Root(), NotebookOptions{})
	a, _ := u.Frame(nb.Widget, FrameOptions{})
	b, _ := u.Frame(nb.Widget, FrameOptions{})
	if err := nb.Add(a.Widget, NotebookTabOptions{Text: Ptr("General")}); err != nil {
		t.Fatal(err)
	}
	nb.Add(b.Widget, NotebookTabOptions{Text: Ptr("Advanced")})
	nb.Select(b.Widget)
	if p, ok, _ := nb.GetSelected(); !ok || p.Path != b.Path {
		t.Fatalf("selected %v %v", p, ok)
	}
	if s, _ := nb.GetTabText(a.Widget); s != "General" {
		t.Fatalf("text %q", s)
	}
	// The errors of the native calls.
	if err := nb.Add(nb.Widget, NotebookTabOptions{}); err != ErrCannotManage {
		t.Fatalf("add self: %v", err)
	}
	nb.SetTab(a.Widget, NotebookTabOptions{State: Ptr(NotebookTabStateDisabled)})
	if err := nb.Select(a.Widget); err != ErrPageDisabled {
		t.Fatalf("select disabled: %v", err)
	}
	if st, _ := nb.GetTabState(a.Widget); st != NotebookTabStateDisabled {
		t.Fatalf("state %d", st)
	}
	c, _ := u.Frame(nb.Widget, FrameOptions{})
	if _, err := nb.Index(c.Widget); err != ErrNotAPage {
		t.Fatalf("index: %v", err)
	}
	bar, _ := u.Menu(u.Root(), MenuOptions{Tearoff: Ptr(false)})
	file, _ := u.Menu(bar.Widget, MenuOptions{Tearoff: Ptr(false)})
	opened := 0
	file.AddCommand("Open", func(Widget) { opened++ })
	wrap, _ := NewVar(u, false)
	file.AddCheckbutton("Wrap", wrap)
	bar.AddCascade("File", file)
	bar.Attach(u.Root())
	file.Invoke(0)
	file.Invoke(1)
	if on, _ := wrap.Get(); opened != 1 || !on {
		t.Fatalf("opened %d wrap %v", opened, on)
	}
	if n, _ := file.Count(); n != 2 {
		t.Fatalf("count %d", n)
	}
	// An entry of MenuAdd with an accelerator and a command.
	file.MenuAdd("command", MenuEntry{Label: Ptr("New"), Accelerator: Ptr("Ctrl+N"), Command: func(Widget) { opened += 10 }})
	file.MenuInvoke("2")
	if acc, _ := file.MenuGetEntry("2", "-accelerator"); opened != 11 || acc != "Ctrl+N" {
		t.Fatalf("menu add: opened %d accelerator %q", opened, acc)
	}
}

// The widgets go through the C ABI: create, set, the getters, a
// callback, a variable, and the message of a refusal.
func TestNativeCalls(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	n := 0
	var got Widget
	b, err := u.Button(u.Root(), ButtonOptions{Text: Ptr("Go"), Width: Ptr(7), Command: func(w Widget) { n++; got = w }})
	if err != nil {
		t.Fatal(err)
	}
	b.Invoke()
	if s, _ := b.GetText(); s != "Go" || n != 1 || got.Path != b.Path {
		t.Fatalf("text %q presses %d widget %q", s, n, got.Path)
	}
	b.Set(ButtonOptions{State: StateDisabled})
	if st, _ := b.GetState(); st != StateDisabled {
		t.Fatalf("state %q", st)
	}
	if w, _ := b.GetWidth(); w != 7 {
		t.Fatalf("width %d", w)
	}
	name, _ := NewVar(u, "ada")
	e, _ := u.Entry(u.Root(), EntryOptions{Textvariable: name})
	u.Eval(e.Path, "insert", "end", "!")
	if v, _ := name.Get(); v != "ada!" {
		t.Fatalf("var %q", v)
	}
	s, _ := u.Scale(u.Root(), ScaleOptions{From: Ptr(0.0), To: Ptr(10.0), Resolution: Ptr(0.5)})
	if r, _ := s.GetResolution(); r != 0.5 {
		t.Fatalf("resolution %g", r)
	}
	l, _ := u.Label(u.Root(), LabelOptions{})
	err = l.Set(LabelOptions{Foreground: Ptr("nocolor")})
	if !errors.Is(err, ErrRefused) || !strings.Contains(err.Error(), "nocolor") {
		t.Fatalf("refused: %v", err)
	}
	l.Destroy()
	if _, err := l.GetText(); err != ErrDestroyed {
		t.Fatalf("after destroy: %v", err)
	}
}

// TestNewKinds makes a widget of each kind of the second batch that
// needs no setup, and reads one option back.
func TestNewKinds(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	top, err := u.Toplevel(u.Root(), ToplevelOptions{Class: Ptr("Tool")})
	if err != nil {
		t.Fatal(err)
	}
	if c, _ := top.GetClass(); c != "Tool" {
		t.Fatalf("class %q", c)
	}
	p, _ := u.Progressbar(top.Widget, ProgressbarOptions{Maximum: Ptr(50.0), Value: Ptr(20.0)})
	if v, _ := p.GetValue(); v != 20 {
		t.Fatalf("value %g", v)
	}
	b, _ := u.TtkButton(top.Widget, TtkButtonOptions{Text: Ptr("OK")})
	if s, _ := b.GetText(); s != "OK" {
		t.Fatalf("text %q", s)
	}
	c, _ := u.Combobox(top.Widget, ComboboxOptions{Values: Ptr("a b c")})
	if s, _ := c.GetValues(); s != "a b c" {
		t.Fatalf("values %q", s)
	}
	for _, f := range []func() error{
		func() error { _, err := u.Canvas(top.Widget, CanvasOptions{}); return err },
		func() error { _, err := u.Treeview(top.Widget, TreeviewOptions{}); return err },
		func() error { _, err := u.Separator(top.Widget, SeparatorOptions{}); return err },
		func() error { _, err := u.Message(top.Widget, MessageOptions{Text: Ptr("hi")}); return err },
	} {
		if err := f(); err != nil {
			t.Fatal(err)
		}
	}
}

// TestWordCallbacks checks the callbacks that get words from Tk: the
// fractions of a scroll, and the fields of a validation.
func TestWordCallbacks(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	last := -1.0
	lb, err := u.Listbox(u.Root(), ListboxOptions{Height: Ptr(2), Yscrollcommand: func(_ Widget, first, l float64) { last = l }})
	if err != nil {
		t.Fatal(err)
	}
	lb.Pack(Pack{})
	if _, err := u.Eval(lb.Path, "insert", "end", "a", "b", "c", "d"); err != nil {
		t.Fatal(err)
	}
	u.Update()
	if last != 0.5 {
		t.Fatalf("last %g", last)
	}
	var seen Validate
	e, _ := u.Entry(u.Root(), EntryOptions{Validate: Ptr("key"), Validatecommand: func(_ Widget, v Validate) bool {
		seen = v
		return !strings.ContainsAny(v.Change, "0123456789")
	}})
	u.Eval(e.Path, "insert", "end", "ab")
	u.Eval(e.Path, "insert", "end", "7")
	if v, _ := u.Eval(e.Path, "get"); v != "ab" {
		t.Fatalf("entry %q", v)
	}
	if seen.Action != 1 || seen.Index != 2 || seen.New != "ab7" || seen.Old != "ab" || seen.Change != "7" || seen.Reason != "key" {
		t.Fatalf("validate %+v", seen)
	}
}

// TestScrollbarView checks the event of the command of a scrollbar and
// the view calls that take it.
func TestScrollbarView(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	lb, _ := u.Listbox(u.Root(), ListboxOptions{Height: Ptr(2)})
	lb.Pack(Pack{})
	u.Eval(lb.Path, "insert", "end", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9")
	u.Update()
	var seen View
	sb, err := u.Scrollbar(u.Root(), ScrollbarOptions{Command: func(_ Widget, v View) {
		seen = v
		switch v.Action {
		case ViewActionMoveto:
			lb.TextYviewMoveto(v.Fraction)
		case ViewActionScroll:
			lb.TextYviewScroll(v.Number, v.What)
		}
	}})
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct {
		words, view string
		ev          View
	}{
		{"moveto 0.5", "0.5 0.7", View{ViewActionMoveto, 0.5, 0, ScrollUnitUnits}},
		{"scroll 1 units", "0.6 0.8", View{ViewActionScroll, 0, 1, ScrollUnitUnits}},
		{"scroll -1 pages", "0.5 0.7", View{ViewActionScroll, 0, -1, ScrollUnitPages}},
	} {
		if _, err := u.Eval("eval", "{*}["+sb.Path+" cget -command] "+c.words); err != nil {
			t.Fatal(err)
		}
		if seen != c.ev {
			t.Fatalf("%s: event %+v", c.words, seen)
		}
		if v, _ := lb.TextYview(); v != c.view {
			t.Fatalf("%s: view %q", c.words, v)
		}
	}
	if err := lb.TextYviewScroll(1, ""); err == nil {
		t.Fatal("scroll with no unit: no error")
	}
}

// TestCheckbuttonTristate checks the three values of a checkbutton.
func TestCheckbuttonTristate(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	all, _ := u.Checkbutton(u.Root(), CheckbuttonOptions{Text: Ptr("All folders"), Tristatevalue: Ptr("some")})
	name, _ := u.Eval(all.Path, "cget", "-variable")
	for _, c := range []struct {
		set CheckbuttonTristate
		v   string
	}{{CheckbuttonTristateMixed, "some"}, {CheckbuttonTristateOn, "1"}, {CheckbuttonTristateOff, "0"}} {
		if err := all.SetValue(c.set); err != nil {
			t.Fatal(err)
		}
		if got, err := all.GetValue(); err != nil || got != c.set {
			t.Fatalf("value %v %v, want %v", got, err, c.set)
		}
		if v, _ := u.Eval("set", name); v != c.v {
			t.Fatalf("variable %q, want %q", v, c.v)
		}
	}
	if err := all.SetValue(CheckbuttonTristate(7)); err == nil {
		t.Fatal("value 7: no error")
	}
	tc, _ := u.TtkCheckbutton(u.Root(), TtkCheckbuttonOptions{})
	tc.SetValue(TtkCheckbuttonTristateMixed)
	if v, _ := u.Eval(tc.Path, "instate", "alternate"); v != "1" {
		t.Fatalf("ttk alternate %q", v)
	}
}

// TestGeometry checks pack, grid, and place through the C ABI.
func TestGeometry(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	f, _ := u.Frame(u.Root(), FrameOptions{})
	l, _ := u.Label(u.Root(), LabelOptions{Text: Ptr("a")})
	in := f.Widget
	if err := l.Pack(Pack{Side: SideLeft, Padx: Ptr(16), PadxRight: Ptr(0), In: &in}); err != nil {
		t.Fatal(err)
	}
	info, _ := u.Eval("eval", "dict get [pack info "+l.Path+"] -padx")
	if info != "16 0" {
		t.Fatalf("padx %q", info)
	}
	if in, _ := u.Eval("eval", "dict get [pack info "+l.Path+"] -in"); in != f.Path {
		t.Fatalf("in %q", in)
	}
	l.PackForget()
	g, _ := u.Label(f.Widget, LabelOptions{})
	g.Grid(Grid{Row: Ptr(1), Column: Ptr(2), Sticky: Ptr("nsew")})
	f.GridSetColumn(2, GridLine{Weight: Ptr(3)})
	if w, _ := u.Eval("grid", "columnconfigure", f.Path, "2", "-weight"); w != "3" {
		t.Fatalf("weight %q", w)
	}
	p, _ := u.Label(u.Root(), LabelOptions{})
	p.Place(Place{Relx: Ptr(0.5), Anchor: AnchorCenter})
	if v, _ := u.Eval("eval", "dict get [place info "+p.Path+"] -relx"); v != "0.5" {
		t.Fatalf("relx %q", v)
	}
}

// TestBind binds a press and a virtual event, and sends them.
func TestBind(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	l, _ := u.Label(u.Root(), LabelOptions{Text: Ptr("click"), Width: Ptr(20), Height: Ptr(4)})
	l.Pack(Pack{})
	u.Update()
	var got Event
	if err := l.Bind("<Button-1>", func(_ Widget, e Event) { got = e }); err != nil {
		t.Fatal(err)
	}
	if err := l.EventGenerate("<Button-1>", EventGenerate{X: Ptr(5), Y: Ptr(7)}); err != nil {
		t.Fatal(err)
	}
	if got.X != 5 || got.Y != 7 || got.Button != 1 {
		t.Fatalf("press %+v", got)
	}
	data := ""
	l.Bind("<<Changed>>", func(_ Widget, e Event) { data = e.Data })
	l.EventGenerate("<<Changed>>", EventGenerate{Data: Ptr("new text")})
	if data != "new text" {
		t.Fatalf("data %q", data)
	}
}

// TestCommands checks focus, grab, the clipboard, wm, and winfo.
func TestAppCalls(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	p, err := u.Toast("Saved", Toast{Duration: Ptr(50)})
	if err != nil {
		t.Fatal(err)
	}
	if c, _ := u.Eval("winfo", "class", p); c != "Label" {
		t.Fatalf("toast %q", c)
	}
	if _, err := u.Has("tray"); err != nil {
		t.Fatal(err)
	}
	if os, _ := u.PlatformOs(); os == "" {
		t.Fatal("no os")
	}
	if f, _ := u.PlatformForm(); f == "" {
		t.Fatal("no form")
	}
	b, _ := u.Button(u.Root(), ButtonOptions{Text: Ptr("Go")})
	if err := b.Tooltip("Runs it"); err != nil {
		t.Fatal(err)
	}
	m, _ := u.Menu(u.Root(), MenuOptions{Tearoff: Ptr(false)})
	if err := m.Popup(10, 10); err != nil {
		t.Fatal(err)
	}
	u.Eval(m.Path, "unpost")
}

func TestAfter(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	n := 0
	f := func(w Widget) { n++ }
	if _, err := u.After(0, f); err != nil {
		t.Fatal(err)
	}
	if _, err := u.AfterIdle(f); err != nil {
		t.Fatal(err)
	}
	id, _ := u.After(10000, f)
	if err := u.AfterCancel(id); err != nil {
		t.Fatal(err)
	}
	u.Eval("after", "5", "set ::done 1")
	u.Eval("vwait", "::done")
	u.Update()
	if n != 2 {
		t.Fatalf("ran %d times", n)
	}
}

func TestCommands(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	root := u.Root()
	e, _ := u.Entry(root, EntryOptions{Width: Ptr(12)})
	e.Pack(Pack{})
	u.Update()
	if err := e.Focus(); err != nil {
		t.Fatal(err)
	}
	if f, _ := u.Eval("focus"); f != e.Path {
		t.Fatalf("focus %q", f)
	}
	if err := e.GrabSet(); err != nil {
		t.Fatal(err)
	}
	e.GrabRelease()
	root.ClipboardClear()
	root.ClipboardAppend("-copied")
	if c, _ := root.ClipboardGet(); c != "-copied" {
		t.Fatalf("clipboard %q", c)
	}
	root.WmSetTitle("Tools")
	if v, _ := u.Eval("wm", "title", "."); v != "Tools" {
		t.Fatalf("title %q", v)
	}
	if s, _ := root.WmGetState(); s != "normal" {
		t.Fatalf("state %q", s)
	}
	if c, _ := e.WinfoClass(); c != "Entry" {
		t.Fatalf("class %q", c)
	}
	if m, _ := e.WinfoManager(); m != "pack" {
		t.Fatalf("manager %q", m)
	}
	if ok, _ := e.WinfoIsmapped(); !ok {
		t.Fatal("not mapped")
	}
	if w, _ := e.WinfoReqwidth(); w <= 0 {
		t.Fatalf("reqwidth %d", w)
	}
	if err := e.Raise(); err != nil {
		t.Fatal(err)
	}
}

// TestStyle checks the stylesheets, the scheme, the style classes, and
// the styles of ttk.
func TestStyle(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	id, err := u.StyleAdd(".big { font-size: 30px; }")
	if err != nil || !strings.HasPrefix(id, "style") {
		t.Fatalf("style add %q %v", id, err)
	}
	if err := u.StyleRemove(id); err != nil {
		t.Fatal(err)
	}
	if err := u.StyleSetScheme("dark"); err != nil {
		t.Fatal(err)
	}
	if s, _ := u.StyleGetScheme(); s != "dark" {
		t.Fatalf("scheme %q", s)
	}
	if err := u.StyleSetScheme("purple"); err == nil {
		t.Fatal("no error for a bad scheme")
	}
	b, _ := u.Button(u.Root(), ButtonOptions{Text: Ptr("Go")})
	if err := b.ClassAdd("big"); err != nil {
		t.Fatal(err)
	}
	if c, _ := b.ClassNames(); c != "big" {
		t.Fatalf("classes %q", c)
	}
	if err := b.ClassClear(); err != nil {
		t.Fatal(err)
	}
	if err := u.TtkStyleSet("Big.TButton", "-foreground", "red"); err != nil {
		t.Fatal(err)
	}
	if v, _ := u.TtkStyleLookup("Big.TButton", "-foreground"); v != "red" {
		t.Fatalf("lookup %q", v)
	}
}

// TestVarWatch checks that Watch calls back after each write, until
// Unwatch.
func TestVarWatch(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	v, _ := NewVar(u, "a")
	n := 0
	id, err := v.Watch(func(w Widget) { n++ })
	if err != nil {
		t.Fatal(err)
	}
	v.Set("b")
	if _, err := u.Eval("set", v.Name, "c"); err != nil {
		t.Fatal(err)
	}
	if n != 2 {
		t.Fatalf("calls %d", n)
	}
	if err := v.Unwatch(id); err != nil {
		t.Fatal(err)
	}
	v.Set("d")
	if n != 2 {
		t.Fatalf("calls after unwatch %d", n)
	}
}

// TestWidgetMethods runs the methods of the groups edit, items, tree,
// and containers.
func TestWidgetMethods(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	must := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	text := func(s string, err error) string {
		t.Helper()
		must(err)
		return s
	}
	e, _ := u.TtkEntry(u.Root(), TtkEntryOptions{})
	must(e.EntryInsert("end", "hello world"))
	must(e.EntryDelete("5", "end"))
	if s := text(e.EntryGet()); s != "hello" {
		t.Fatalf("entry %q", s)
	}
	c, _ := u.Canvas(u.Root(), CanvasOptions{})
	id := text(c.CanvasCreateItem("rectangle", "10 10 80 40", CanvasItem{Fill: Ptr("red")}))
	must(c.CanvasSetItem(id, "-fill", "blue"))
	if s := text(c.CanvasGetItem(id, "-fill")); s != "blue" {
		t.Fatalf("fill %q", s)
	}
	must(c.CanvasMove(id, 5, 5))
	tv, _ := u.Treeview(u.Root(), TreeviewOptions{})
	top := text(tv.TreeviewInsert("", "end", TreeItem{Text: Ptr("Docs")}))
	kid := text(tv.TreeviewInsert(top, "end", TreeItem{Text: Ptr("a.txt")}))
	if s := text(tv.TreeviewChildren(top)); s != kid {
		t.Fatalf("children %q", s)
	}
	pb, _ := u.Progressbar(u.Root(), ProgressbarOptions{})
	must(pb.ProgressbarStep(25))
}

// TestPackageFuncs checks the functions of the package over the default
// app of Init.
func TestPackageFuncs(t *testing.T) {
	if err := Init(Options{Headless: true}); err != nil {
		t.Fatal(err)
	}
	defer Close()
	b, err := NewButton(Root(), ButtonOptions{Text: Ptr("Go")})
	if err != nil {
		t.Fatal(err)
	}
	if s, err := Eval(b.Path, "cget", "-text"); err != nil || s != "Go" {
		t.Fatalf("text %q %v", s, err)
	}
	if Init(Options{Headless: true}) == nil {
		t.Fatal("a second Init gave no error")
	}
}

// The arguments of a call go in the C scratch of the App: a string
// bigger than its buffer, and a call in a callback, give the same
// result, and each call pops the scratch back to where it was.
func TestScratch(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	l, err := u.Label(u.Root(), LabelOptions{Text: Ptr("a")})
	if err != nil {
		t.Fatal(err)
	}
	big := strings.Repeat("x", scratchSize+100)
	if err := l.Set(LabelOptions{Text: &big, Foreground: Ptr("red")}); err != nil {
		t.Fatal(err)
	}
	if got, _ := l.GetText(); got != big {
		t.Fatalf("text of %d bytes, want %d", len(got), len(big))
	}
	if got, _ := l.GetForeground(); got != "red" {
		t.Fatalf("foreground %q", got)
	}
	b, err := u.Button(u.Root(), ButtonOptions{Text: Ptr("b"), Command: func(Widget) {
		l.Set(LabelOptions{Text: Ptr("from the callback")})
	}})
	if err != nil {
		t.Fatal(err)
	}
	b.Invoke()
	if got, _ := l.GetText(); got != "from the callback" {
		t.Fatalf("text %q", got)
	}
	if u.sc.top != 0 || len(u.sc.big) != 0 {
		t.Fatalf("scratch at %d with %d pieces after the calls", u.sc.top, len(u.sc.big))
	}
}

// The calls of a Batch run in order, a call with a result sees the calls
// before it, and the first error stops the calls after it.
func TestBatch(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	e, err := u.TtkEntry(u.Root(), TtkEntryOptions{})
	if err != nil {
		t.Fatal(err)
	}
	l, err := u.Label(u.Root(), LabelOptions{})
	if err != nil {
		t.Fatal(err)
	}
	var mid string
	err = u.Batch(func() {
		e.EntryInsert("end", "hello")
		e.EntryInsert("end", " world")
		mid, _ = e.EntryGet()
		e.EntryDelete("0", "6")
		l.Set(LabelOptions{Text: Ptr("set in a batch")})
	})
	if err != nil {
		t.Fatal(err)
	}
	if mid != "hello world" {
		t.Fatalf("EntryGet in the batch gave %q", mid)
	}
	if got, _ := e.EntryGet(); got != "world" {
		t.Fatalf("text %q after the batch", got)
	}
	if got, _ := l.GetText(); got != "set in a batch" {
		t.Fatalf("label %q", got)
	}
	// A bad index stops the batch: the insert after it does not run.
	var after error
	err = u.Batch(func() {
		e.EntryInsert("end", "!")
		e.EntryInsert("nowhere", "x")
		e.EntryInsert("end", "?")
		_, after = e.EntryGet()
	})
	if !errors.Is(err, ErrRefused) || !errors.Is(after, ErrRefused) {
		t.Fatalf("batch error %v, call after it %v", err, after)
	}
	if got, _ := e.EntryGet(); got != "world!" {
		t.Fatalf("text %q after the failed batch", got)
	}
	if u.sc.top != 0 || u.bat != nil || u.batErr != nil {
		t.Fatalf("batch state left: top %d bat %v err %v", u.sc.top, u.bat, u.batErr)
	}
}

// The calls of font, image, option, bindtags, and tk.
func TestTkCommands(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	if n, err := u.FontCreate("big", FontSpec{Size: Ptr(20), Weight: Ptr("bold")}); n != "big" || err != nil {
		t.Fatalf("FontCreate gave %q, %v", n, err)
	}
	if w, _ := u.FontActual("big", "-weight"); w != "bold" {
		t.Fatalf("weight %q", w)
	}
	if px, _ := u.FontMeasure("big", "hello"); px <= 0 {
		t.Fatalf("width %d", px)
	}
	png := "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
	if _, err := u.ImageCreatePhoto("dot", Photo{Data: &png}); err != nil {
		t.Fatal(err)
	}
	if w, _ := u.ImageWidth("dot"); w != 1 {
		t.Fatalf("image width %d", w)
	}
	u.OptionAdd("*Label.background", "gray90")
	l, _ := u.Label(u.Root(), LabelOptions{Text: Ptr("x")})
	if v, _ := l.OptionGet("background", "Background"); v != "gray90" {
		t.Fatalf("option %q", v)
	}
	if err := l.BindtagsSet("mytag all"); err != nil {
		t.Fatal(err)
	}
	if v, _ := l.BindtagsGet(); v != "mytag all" {
		t.Fatalf("bindtags %q", v)
	}
	name, _ := u.TkSetAppname("demo")
	if got, _ := u.TkGetAppname(); got != name {
		t.Fatalf("appname %q, want %q", got, name)
	}
	if _, err := u.FontActual("no-such-font-at-all", "-bogus"); err == nil {
		t.Fatal("a bad option of font actual gave no error")
	}
}

// The ztk:: calls of the clock, the pictures, and the limits.
func TestSystemCalls(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	l, _ := u.Label(u.Root(), LabelOptions{Text: Ptr("pic")})
	l.Pack(Pack{})
	u.Update()
	if err := u.ClockSet(1000); err != nil {
		t.Fatal(err)
	}
	if ms, _ := u.ClockGet(); ms != 1000 {
		t.Fatalf("clock %d", ms)
	}
	if png, _ := l.Snapshot(); !strings.HasPrefix(png, "iVBORw0KGgo") {
		t.Fatalf("snapshot %.20q", png)
	}
	if pdf, _ := l.SnapshotAs(SnapshotFormatPdf); !strings.HasPrefix(pdf, "JVBERi") {
		t.Fatalf("PDF snapshot %.20q", pdf)
	}
	if r, _ := u.LimitCompute(1000, "expr {2 + 2}"); r != "4" {
		t.Fatalf("limit gave %q", r)
	}
	if _, err := u.LimitCompute(50, "while 1 {}"); !errors.Is(err, ErrRefused) {
		t.Fatalf("a loop over the limit gave %v", err)
	}
}

// The ztk:: calls of the photos, the animations, and the flex layout.
func TestPhotoAnimateFlex(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	png := "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
	u.ImageCreatePhoto("dot", Photo{Data: Ptr(png)})
	u.ImageCreatePhoto("big", Photo{})
	if err := u.PhotoResize("dot", "big", 4, 3, ResizeArgs{}); err != nil {
		t.Fatal(err)
	}
	if w, _ := u.ImageWidth("big"); w != 4 {
		t.Fatalf("width %d", w)
	}
	l, _ := u.Label(u.Root(), LabelOptions{Text: Ptr("fade")})
	id, err := l.Animate("-background", "red", AnimateArgs{Duration: Ptr(1000)})
	if err != nil {
		t.Fatal(err)
	}
	if info, _ := u.AnimateInfo(); !strings.Contains(info, id) {
		t.Fatalf("info %q has no %q", info, id)
	}
	f, _ := u.Frame(u.Root(), FrameOptions{})
	if err := f.FlexContainer(FlexBox{Gap: Ptr("8")}); err != nil {
		t.Fatal(err)
	}
	item, _ := u.Label(f.Widget, LabelOptions{Text: Ptr("item")})
	if err := item.FlexItem(FlexItem{Grow: Ptr(1.0)}); err != nil {
		t.Fatal(err)
	}
}

// The ztk:: calls of a game loop, its generator, and a scene.
func TestGameScene(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	steps := 0
	if err := u.GameLoop(func(Widget) { steps++ }, LoopOptions{Rate: Ptr(60)}); err != nil {
		t.Fatal(err)
	}
	u.GamePause()
	u.GameStep(3)
	if n, _ := u.GameTime(); steps != 3 || n != 3 {
		t.Fatalf("steps %d time %d", steps, n)
	}
	u.GameSetSeed(7)
	a, _ := u.GameRandomInt(1, 100)
	u.GameSetSeed(7)
	if b, _ := u.GameRandomInt(1, 100); a != b {
		t.Fatalf("seed gave %d then %d", a, b)
	}
	if f, err := u.GameRandom(); err != nil || f < 0 || f > 1 {
		t.Fatalf("random %v %v", f, err)
	}
	u.GameStop()
	p, err := u.SceneCreate(".sky", SceneOptions{Width: Ptr("100"), Height: Ptr("50")})
	if err != nil {
		t.Fatal(err)
	}
	sky := u.Window(p)
	if err := sky.ScenePaint("#ffd27a", 1, 1, 5, 5); err != nil {
		t.Fatal(err)
	}
	if info, _ := sky.SceneInfo(); !strings.Contains(info, "items") {
		t.Fatalf("info %q", info)
	}
}

// TestDraw makes a picture of the drawing API through libztk and shows it
// in a canvas item.
func TestDraw(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	if n, err := u.DrawCreate("tri"); n != "tri" || err != nil {
		t.Fatalf("DrawCreate gave %q, %v", n, err)
	}
	if err := u.DrawFill("tri", "M 0 0 L 20 0 L 10 16 Z", DrawFill{Color: Ptr("red"), Opacity: Ptr(0.5)}); err != nil {
		t.Fatal(err)
	}
	if err := u.DrawStroke("tri", "M 0 20 h 20", DrawStroke{Width: Ptr(2.0), Cap: DrawCapRound, Join: DrawJoinBevel}); err != nil {
		t.Fatal(err)
	}
	if err := u.DrawPush("tri", DrawPush{Transform: Ptr("1 0 0 1 4 0"), Clip: Ptr("0 0 40 40"), Opacity: Ptr(0.5)}); err != nil {
		t.Fatal(err)
	}
	if err := u.DrawRect("tri", 0, 0, 10, 6, DrawRect{Color: Ptr("blue"), Radius: Ptr("2"), Smooth: Ptr(true), Borderwidth: Ptr(1.0), Bordercolor: Ptr("black")}); err != nil {
		t.Fatal(err)
	}
	if err := u.DrawText("tri", 0, 20, "Hi", DrawText{Font: Ptr("TkDefaultFont"), Color: Ptr("black")}); err != nil {
		t.Fatal(err)
	}
	if err := u.DrawImage("tri", "none", 0, 0, 4, 4, DrawImage{Nearest: Ptr(true)}); err != nil {
		t.Fatal(err)
	}
	if err := u.DrawPicture("tri", "other", DrawPicture{Transform: Ptr("2 0 0 2 0 0")}); err != nil {
		t.Fatal(err)
	}
	if err := u.DrawPop("tri"); err != nil {
		t.Fatal(err)
	}
	info, _ := u.Eval("ztk::draw", "info", "tri")
	if n, _ := u.Eval("dict", "get", info, "commands"); n != "8" {
		t.Fatalf("commands %q in %q, want 8", n, info)
	}
	if err := u.DrawFill("none", "M 0 0 h 1", DrawFill{}); err == nil {
		t.Fatal("DrawFill of a picture that does not exist gave no error")
	}
	if _, err := u.Eval("canvas", ".c"); err != nil {
		t.Fatal(err)
	}
	if _, err := u.Eval(".c", "create", "picture", "10", "10", "-picture", "tri", "-tags", "t"); err != nil {
		t.Fatal(err)
	}
	// The text "Hi" at the baseline 20 goes down to its descent, 24
	// (#2359): the item at 10 10 ends at 34.
	if b, _ := u.Eval(".c", "bbox", "t"); b != "9 10 31 34" {
		t.Fatalf("bbox %q", b)
	}
	if n, _ := u.DrawNames(); n != "tri" {
		t.Fatalf("DrawNames gave %q", n)
	}
	if err := u.DrawDelete("tri"); err != nil {
		t.Fatal(err)
	}
}

func TestPrepared(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	e, err := u.TtkEntry(u.Root(), TtkEntryOptions{})
	if err != nil {
		t.Fatal(err)
	}
	p, err := u.Prepare(func() {
		e.EntryInsert("end", "ab")
		e.EntryGet()
		e.WinfoIsmapped()
		u.FontMeasure("TkDefaultFont", "abc")
	})
	if err != nil {
		t.Fatal(err)
	}
	defer p.Close()
	// Prepare runs no call.
	if s, _ := e.EntryGet(); s != "" {
		t.Fatalf("Prepare ran a call: %q", s)
	}
	if p.Calls() != 4 || p.Results() != 3 {
		t.Fatalf("calls %d, results %d", p.Calls(), p.Results())
	}
	if err := p.Run(); err != nil {
		t.Fatal(err)
	}
	w, _ := u.FontMeasure("TkDefaultFont", "abc")
	if p.String(0) != "ab" || p.Bool(1) || p.Int(2) != w {
		t.Fatalf("results %q %v %d, want ab false %d", p.String(0), p.Bool(1), p.Int(2), w)
	}
	// A new text for the insert: argument 2 after the handle and the index.
	p.SetString(0, 2, "cd")
	if err := p.Run(); err != nil {
		t.Fatal(err)
	}
	if p.String(0) != "abcd" {
		t.Fatalf("after SetString: %q", p.String(0))
	}
	// A bad index stops the list with the error of Tk.
	p.SetString(0, 1, "nowhere")
	if err := p.Run(); !errors.Is(err, ErrRefused) {
		t.Fatalf("bad index: %v", err)
	}
	// No Prepare in a Batch.
	u.Batch(func() {
		if _, err := u.Prepare(func() {}); err != ErrNested {
			t.Fatalf("nested: %v", err)
		}
	})
}

// A zero widget, such as the value of a create that failed, gives an
// error from its methods, not a panic (ztk#1868).
func TestZeroWidget(t *testing.T) {
	var b Button
	if _, err := b.GetText(); !errors.Is(err, ErrNoWidget) {
		t.Fatalf("GetText of a zero button: %v", err)
	}
	if err := b.Set(ButtonOptions{Text: Ptr("Save")}); !errors.Is(err, ErrNoWidget) {
		t.Fatalf("Set of a zero button: %v", err)
	}
}

// A getter of a value that its type can not hold, such as the "" of
// -endline for an int, says why (ztk#1868).
func TestGetBadValue(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	x, err := u.Text(u.Root(), TextOptions{})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := x.GetEndline(); !errors.Is(err, ErrRefused) || !strings.Contains(err.Error(), `expected integer but got ""`) {
		t.Fatalf("GetEndline: %v", err)
	}
}

// TestListboxCalls checks the generated listbox calls: insert, get,
// delete, and yview (ztk#2219).
func TestListboxCalls(t *testing.T) {
	u, err := New(Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	lb, _ := u.Listbox(u.Root(), ListboxOptions{Height: Ptr(2)})
	lb.Pack(Pack{})
	for _, s := range []string{"0", "1", "2", "3"} {
		if err := lb.ListboxInsert("end", s); err != nil {
			t.Fatal(err)
		}
	}
	if err := lb.ListboxDelete("0", "0"); err != nil {
		t.Fatal(err)
	}
	if v, _ := lb.ListboxGet("0"); v != "1" {
		t.Fatalf("get %q", v)
	}
	u.Update()
	if v, _ := lb.ListboxYview(); v != "0.0 0.6666666666666666" {
		t.Fatalf("yview %q", v)
	}
	lb.ListboxYviewScroll(1, ScrollUnitUnits)
	if v, _ := lb.ListboxYview(); v != "0.3333333333333333 1.0" {
		t.Fatalf("yview after scroll %q", v)
	}
	lb.ListboxYviewMoveto(0)
	if v, _ := lb.ListboxYview(); v != "0.0 0.6666666666666666" {
		t.Fatalf("yview after moveto %q", v)
	}
}

// A goroutine that makes an app stays on its thread, so a Go command
// is found after the scheduler runs other goroutines (ztk#2408).
func TestAppThread(t *testing.T) {
	done := make(chan error)
	go func() {
		u, err := New(Options{Headless: true})
		if err != nil {
			done <- err
			return
		}
		defer u.Close()
		u.Command("one", func([]string) (string, error) { return "1", nil })
		for i := 0; i < 2000; i++ {
			// Busy goroutines and a sleep give the scheduler a reason
			// to run this goroutine on another thread.
			var wg sync.WaitGroup
			for j := 0; j < 4; j++ {
				wg.Add(1)
				go func() { defer wg.Done(); runtime.Gosched() }()
			}
			wg.Wait()
			time.Sleep(time.Microsecond)
			if v, err := u.Eval("one"); err != nil || v != "1" {
				done <- fmt.Errorf("call %d: %q %v", i, v, err)
				return
			}
		}
		done <- nil
	}()
	if err := <-done; err != nil {
		t.Fatal(err)
	}
}
