// The spinbox example of docs/widgets/entry.md in Go.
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
	ztk.Title("Print")
	ztk.StyleAdd("Label.muted { color: var(--muted); }")
	ztk.Toplevel{Widget: root}.Set(ztk.ToplevelOptions{Padx: ztk.Ptr(16), Pady: ztk.Ptr(16)})
	lc, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("Copies")})
	copies, _ := ztk.NewSpinbox(root, ztk.SpinboxOptions{From: ztk.Ptr(1.0), To: ztk.Ptr(99.0), Width: ztk.Ptr(6)})
	ls, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("Paper")})
	paper, _ := ztk.NewSpinbox(root, ztk.SpinboxOptions{Values: ztk.Ptr("A4 A5 Letter Legal"), State: ztk.EntryStateReadonly, Width: ztk.Ptr(8)})
	status, _ := ztk.NewLabel(root, ztk.LabelOptions{})
	status.ClassAdd("muted")
	send, _ := ztk.NewButton(root, ztk.ButtonOptions{Text: ztk.Ptr("Print"), Command: func(ztk.Widget) {
		n, _ := copies.EntryGet()
		p, _ := paper.EntryGet()
		status.Set(ztk.LabelOptions{Text: ztk.Ptr(n + " × " + p + " sent to the printer")})
	}})
	send.ClassAdd("primary")
	lc.Grid(ztk.Grid{Row: ztk.Ptr(0), Column: ztk.Ptr(0), Sticky: ztk.Ptr("e"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(4)})
	copies.Grid(ztk.Grid{Row: ztk.Ptr(0), Column: ztk.Ptr(1), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(4)})
	ls.Grid(ztk.Grid{Row: ztk.Ptr(1), Column: ztk.Ptr(0), Sticky: ztk.Ptr("e"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(4)})
	paper.Grid(ztk.Grid{Row: ztk.Ptr(1), Column: ztk.Ptr(1), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(4)})
	send.Grid(ztk.Grid{Row: ztk.Ptr(2), Column: ztk.Ptr(1), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(8)})
	status.Grid(ztk.Grid{Row: ztk.Ptr(3), Column: ztk.Ptr(1), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(8)})
	ztk.Run()
}
