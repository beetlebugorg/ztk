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
