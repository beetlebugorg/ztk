// The ttk-range example of docs/widgets/ttk.md in Go: a combobox, a
// spinbox, a scale, and two progress bars, one on the variable of the
// scale.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"fmt"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	ztk.Title("Export video")
	f, _ := ztk.NewTtkFrame(root, ztk.TtkFrameOptions{Padding: ztk.Ptr("16")})
	// The scale and the bar Level share the variable.
	level, _ := ztk.Variable("60")
	quality, _ := ztk.NewCombobox(f.Widget, ztk.ComboboxOptions{Values: ztk.Ptr("720p 1080p 4K"), State: ztk.Ptr("readonly"), Width: ztk.Ptr(8)})
	quality.ComboboxSetCurrent("1")
	quality.Bind("<<ComboboxSelected>>", func(w ztk.Widget, e ztk.Event) {
		q, _ := quality.EntryGet()
		fmt.Println("quality:", q)
	})
	copies, _ := ztk.NewTtkSpinbox(f.Widget, ztk.TtkSpinboxOptions{From: ztk.Ptr(1.0), To: ztk.Ptr(10.0), Width: ztk.Ptr(4)})
	copies.EntrySetText("1")
	volume, _ := ztk.NewTtkScale(f.Widget, ztk.TtkScaleOptions{From: ztk.Ptr(0.0), To: ztk.Ptr(100.0), Variable: level})
	bar, _ := ztk.NewProgressbar(f.Widget, ztk.ProgressbarOptions{Maximum: ztk.Ptr(100.0), Variable: level})
	busy, _ := ztk.NewProgressbar(f.Widget, ztk.ProgressbarOptions{Mode: ztk.Ptr("indeterminate")})
	rows := []struct {
		label  string
		field  ztk.Widget
		sticky string
	}{
		{"Quality", quality.Widget, "w"},
		{"Copies", copies.Widget, "w"},
		{"Volume", volume.Widget, "ew"},
		{"Level", bar.Widget, "ew"},
		{"Upload", busy.Widget, "ew"},
	}
	for i, r := range rows {
		l, _ := ztk.NewTtkLabel(f.Widget, ztk.TtkLabelOptions{Text: ztk.Ptr(r.label)})
		l.Grid(ztk.Grid{Row: ztk.Ptr(i), Column: ztk.Ptr(0), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(0), PadxRight: ztk.Ptr(12), Pady: ztk.Ptr(4)})
		r.field.Grid(ztk.Grid{Row: ztk.Ptr(i), Column: ztk.Ptr(1), Sticky: ztk.Ptr(r.sticky), Pady: ztk.Ptr(4)})
	}
	f.GridSetColumn(1, ztk.GridLine{Weight: ztk.Ptr(1)})
	f.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true)})
	ztk.After(500, func(ztk.Widget) { busy.ProgressbarStart(50) })
	ztk.Run()
}
