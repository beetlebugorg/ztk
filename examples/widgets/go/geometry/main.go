// The geometry example of docs/widgets/geometry.md in Go: pack, grid, and
// place in one window.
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
	ztk.Title("Contact")
	ztk.StyleAdd("Label.badge { background: var(--accent); color: var(--accent-fg); border-radius: 9px; padding: 1px 8px; font-size: 11px; }")

	// pack: a toolbar at the top, a status line at the bottom.
	bar, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	for _, text := range []string{"New", "Open"} {
		b, _ := ztk.NewButton(bar.Widget, ztk.ButtonOptions{Text: ztk.Ptr(text)})
		b.Pack(ztk.Pack{Side: ztk.SideLeft, Padx: ztk.Ptr(0), PadxRight: ztk.Ptr(8)})
	}
	bar.Pack(ztk.Pack{Side: ztk.SideTop, Fill: ztk.FillX, Padx: ztk.Ptr(16), Pady: ztk.Ptr(16), PadyBottom: ztk.Ptr(8)})
	status, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("Ready"), Anchor: ztk.AnchorW})
	status.Pack(ztk.Pack{Side: ztk.SideBottom, Fill: ztk.FillX, Padx: ztk.Ptr(16), Pady: ztk.Ptr(8)})

	// grid: a form with a column that grows.
	form, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	for row, text := range []string{"Name", "Email"} {
		l, _ := ztk.NewLabel(form.Widget, ztk.LabelOptions{Text: ztk.Ptr(text)})
		e, _ := ztk.NewEntry(form.Widget, ztk.EntryOptions{})
		l.Grid(ztk.Grid{Row: ztk.Ptr(row), Column: ztk.Ptr(0), Sticky: ztk.Ptr("e"), Padx: ztk.Ptr(4), Pady: ztk.Ptr(4)})
		e.Grid(ztk.Grid{Row: ztk.Ptr(row), Column: ztk.Ptr(1), Sticky: ztk.Ptr("ew"), Padx: ztk.Ptr(4), Pady: ztk.Ptr(4)})
	}
	form.GridSetColumn(1, ztk.GridLine{Weight: ztk.Ptr(1)})
	form.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true), Padx: ztk.Ptr(12)})

	// place: a badge in the corner of the form.
	badge, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("New")})
	badge.ClassAdd("badge")
	badge.Place(ztk.Place{In: &form.Widget, Relx: ztk.Ptr(1.0), X: ztk.Ptr(4), Y: ztk.Ptr(-6), Anchor: ztk.AnchorNe})
	ztk.Run()
}
