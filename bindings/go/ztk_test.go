package ztk

import (
	"errors"
	"strings"
	"testing"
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
	if p, ok, _ := nb.Selected(); !ok || p.Path != b.Path {
		t.Fatalf("selected %v %v", p, ok)
	}
	if s, _ := nb.TabText(a.Widget); s != "General" {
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
	if st, _ := nb.TabState(a.Widget); st != NotebookTabStateDisabled {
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
}
