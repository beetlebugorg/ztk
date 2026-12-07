package tk_test

import (
	"testing"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
	"github.com/beetlebugorg/ztk/bindings/go/tk"
)

// The names of tk are the names of ztk: both work.
func TestAlias(t *testing.T) {
	var f ztk.Fill = tk.FillBoth
	if f != ztk.FillBoth || tk.SideTop != "top" {
		t.Fatal("tk.FillBoth is not ztk.FillBoth")
	}
	u, err := tk.New(tk.Options{Headless: true})
	if err != nil {
		t.Fatal(err)
	}
	defer u.Close()
	l, err := u.Label(u.Root(), tk.LabelOptions{Text: tk.Ptr("Hi"), Anchor: tk.AnchorW})
	if err != nil {
		t.Fatal(err)
	}
	if err := l.Pack(tk.Pack{Fill: tk.FillBoth, Side: "top"}); err != nil {
		t.Fatal(err)
	}
}
