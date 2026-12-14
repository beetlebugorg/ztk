// The scrollbar example of docs/widgets/range.md in Go.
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
	ztk.Title("Share")
	ztk.Toplevel{Widget: root}.Set(ztk.ToplevelOptions{Padx: ztk.Ptr(16), Pady: ztk.Ptr(16)})
	l, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("Anyone with the link can view the file.")})
	var link ztk.Entry
	var sb ztk.Scrollbar
	link, _ = ztk.NewEntry(root, ztk.EntryOptions{
		Xscrollcommand: func(w ztk.Widget, first, last float64) { sb.ScrollbarSetView(first, last) }})
	sb, _ = ztk.NewScrollbar(root, ztk.ScrollbarOptions{Orient: ztk.Ptr("horizontal"), Command: func(w ztk.Widget, v ztk.View) {
		if v.Action == ztk.ViewActionMoveto {
			link.EntryXviewMoveto(v.Fraction)
		} else {
			link.EntryXviewScroll(v.Number, v.What)
		}
	}})
	link.EntryInsert("0", "https://files.example.com/s/7f3a9c2e/quarterly-report-final-v3.pdf?view=1")
	link.EntryXviewMoveto(0)
	var copy ztk.Button
	// Copy link puts the link on the clipboard.
	copy, _ = ztk.NewButton(root, ztk.ButtonOptions{Text: ztk.Ptr("Copy link"), Command: func(ztk.Widget) {
		text, _ := link.EntryGet()
		copy.ClipboardClear()
		copy.ClipboardAppend(text)
		copy.Set(ztk.ButtonOptions{Text: ztk.Ptr("Copied")})
	}})
	copy.ClassAdd("primary")
	l.Pack(ztk.Pack{Anchor: ztk.AnchorW})
	row := ztk.Pack{Fill: ztk.FillX, Pady: ztk.Ptr(8), PadyBottom: ztk.Ptr(0)}
	link.Pack(row)
	sb.Pack(row)
	copy.Pack(ztk.Pack{Anchor: ztk.AnchorE, Pady: ztk.Ptr(8)})
	ztk.Run()
}
