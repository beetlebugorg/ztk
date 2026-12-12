// The ttk example of docs/widgets/ttk.md in Go: ttk buttons, an entry,
// and a labelframe, with a style for the main action.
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
	ztk.Title("Sync settings")
	ztk.TtkStyleSet("Accent.TButton", "-foreground", "white")
	ztk.TtkStyleSet("Accent.TButton", "-background", "#2563eb")
	ztk.TtkStyleSetMap("Accent.TButton", "-background", "active #1d4ed8")
	notify, _ := ztk.Variable("0")
	wifi, _ := ztk.Variable("1")
	every, _ := ztk.Variable("day")
	f, _ := ztk.NewTtkFrame(root, ztk.TtkFrameOptions{Padding: ztk.Ptr("16")})
	lf, _ := ztk.NewTtkLabelframe(f.Widget, ztk.TtkLabelframeOptions{Text: ztk.Ptr("Account"), Padding: ztk.Ptr("12")})
	name, _ := ztk.NewTtkEntry(lf.Widget, ztk.TtkEntryOptions{Width: ztk.Ptr(24)})
	n, _ := ztk.NewTtkCheckbutton(lf.Widget, ztk.TtkCheckbuttonOptions{Text: ztk.Ptr("Email me"), Variable: notify})
	w, _ := ztk.NewTtkCheckbutton(lf.Widget, ztk.TtkCheckbuttonOptions{Text: ztk.Ptr("Wi-Fi only"), Style: ztk.Ptr("Switch.TCheckbutton"), Variable: wifi})
	s, _ := ztk.NewTtkRadiobutton(lf.Widget, ztk.TtkRadiobuttonOptions{Text: ztk.Ptr("Hourly"), Variable: every, Value: ztk.Ptr("hour")})
	m, _ := ztk.NewTtkRadiobutton(lf.Widget, ztk.TtkRadiobuttonOptions{Text: ztk.Ptr("Daily"), Variable: every, Value: ztk.Ptr("day")})
	sep, _ := ztk.NewSeparator(lf.Widget, ztk.SeparatorOptions{Orient: ztk.Ptr("horizontal")})
	status, _ := ztk.NewTtkLabel(f.Widget, ztk.TtkLabelOptions{Text: ztk.Ptr("Ready")})
	ok, _ := ztk.NewTtkButton(lf.Widget, ztk.TtkButtonOptions{Text: ztk.Ptr("Apply"), Style: ztk.Ptr("Accent.TButton"), Command: func(ztk.Widget) {
		who, _ := name.EntryGet()
		status.Set(ztk.TtkLabelOptions{Text: ztk.Ptr("Saved for " + who)})
	}})
	grip, _ := ztk.NewSizegrip(f.Widget, ztk.SizegripOptions{})
	name.EntryInsert("0", "ada@example.com")
	name.Grid(ztk.Grid{Row: ztk.Ptr(0), Column: ztk.Ptr(0), Columnspan: ztk.Ptr(3), Sticky: ztk.Ptr("ew"), Pady: ztk.Ptr(0), PadyBottom: ztk.Ptr(8)})
	for i, b := range []ztk.Widget{n.Widget, w.Widget, s.Widget, m.Widget} {
		b.Grid(ztk.Grid{Row: ztk.Ptr(1 + i/2), Column: ztk.Ptr(i % 2), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(0), PadxRight: ztk.Ptr(12)})
	}
	sep.Grid(ztk.Grid{Row: ztk.Ptr(3), Column: ztk.Ptr(0), Columnspan: ztk.Ptr(3), Sticky: ztk.Ptr("ew"), Pady: ztk.Ptr(8)})
	ok.Grid(ztk.Grid{Row: ztk.Ptr(4), Column: ztk.Ptr(0), Sticky: ztk.Ptr("w")})
	f.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true)})
	lf.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true)})
	status.Pack(ztk.Pack{Side: ztk.SideLeft, Pady: ztk.Ptr(8), PadyBottom: ztk.Ptr(0)})
	grip.Pack(ztk.Pack{Side: ztk.SideRight, Anchor: ztk.AnchorSe})
	ztk.Run()
}
