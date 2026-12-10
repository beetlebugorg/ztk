// The text example of docs/widgets/text.md in Go.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import ztk "github.com/beetlebugorg/ztk/bindings/go"

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	ztk.Title("Release notes")
	var t ztk.Text
	var sb ztk.Scrollbar
	t, _ = ztk.NewText(root, ztk.TextOptions{Font: ztk.Ptr("TkDefaultFont"), Wrap: ztk.WrapWord, Undo: ztk.Ptr(true),
		Padx: ztk.Ptr(12), Pady: ztk.Ptr(8),
		Yscrollcommand: func(w ztk.Widget, first, last float64) { sb.ScrollbarSetView(first, last) }})
	sb, _ = ztk.NewScrollbar(root, ztk.ScrollbarOptions{Command: func(w ztk.Widget, v ztk.View) {
		if v.Action == ztk.ViewActionMoveto {
			t.TextYviewMoveto(v.Fraction)
		} else {
			t.TextYviewScroll(v.Number, v.What)
		}
	}})
	t.TextSetTag("title", ztk.TextTag{Font: ztk.Ptr("TkDefaultFont 14 bold"), Spacing3: ztk.Ptr(6)})
	t.TextSetTag("link", ztk.TextTag{Foreground: ztk.Ptr("#3b82f6"), Underline: ztk.Ptr(true)})
	t.TextSetTag("step", ztk.TextTag{Lmargin1: ztk.Ptr(4), Lmargin2: ztk.Ptr(22), Spacing1: ztk.Ptr(2)})
	t.TextInsertTagged("end", "ztk 1.2", "title")
	t.TextInsertTagged("end", "\n", "title")
	t.TextInsert("end", "Text is faster now. ")
	t.TextInsertTagged("end", "Read more", "link")
	t.TextInsert("end", "\n\n")
	for _, line := range []string{"Type here.", "Control-z undoes a change.", "A double click selects a word."} {
		t.TextInsertTagged("end", "• ", "step")
		t.TextInsertTagged("end", line, "step")
		t.TextInsertTagged("end", "\n", "step")
	}
	t.TextTagBind("link", "<Enter>", func(w ztk.Widget, e ztk.Event) { t.Set(ztk.TextOptions{Cursor: ztk.Ptr("hand2")}) })
	t.TextTagBind("link", "<Leave>", func(w ztk.Widget, e ztk.Event) { t.Set(ztk.TextOptions{Cursor: ztk.Ptr("xterm")}) })
	t.TextTagAdd("sel", "link.first", "link.last")
	sb.Pack(ztk.Pack{Side: ztk.SideRight, Fill: ztk.FillY, Pady: ztk.Ptr(8)})
	t.Pack(ztk.Pack{Side: ztk.SideLeft, Fill: ztk.FillBoth, Expand: ztk.Ptr(true), Padx: ztk.Ptr(8), PadxRight: ztk.Ptr(0), Pady: ztk.Ptr(8)})
	t.Focus()
	ztk.Run()
}
