// The button example of docs/widgets/basic.md in Go.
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
	ztk.Title("Print queue")
	ztk.StyleAdd("Label.muted { color: var(--muted); }")
	file, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("bracket-v2.gcode"), Font: ztk.Ptr("TkDefaultFont 13 bold")})
	info, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("Ready · 42 minutes · PLA")})
	info.ClassAdd("muted")
	bar, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	var start, stop ztk.Button
	start, _ = ztk.NewButton(bar.Widget, ztk.ButtonOptions{Text: ztk.Ptr("Start print"), Command: func(ztk.Widget) {
		start.Set(ztk.ButtonOptions{State: ztk.StateDisabled})
		stop.Set(ztk.ButtonOptions{State: ztk.StateNormal})
		info.Set(ztk.LabelOptions{Text: ztk.Ptr("Printing layer 1 of 180")})
	}})
	stop, _ = ztk.NewButton(bar.Widget, ztk.ButtonOptions{Text: ztk.Ptr("Stop"), State: ztk.StateDisabled, Command: func(ztk.Widget) {
		stop.Set(ztk.ButtonOptions{State: ztk.StateDisabled})
		start.Set(ztk.ButtonOptions{State: ztk.StateNormal})
		info.Set(ztk.LabelOptions{Text: ztk.Ptr("Stopped · the bed cools down")})
	}})
	start.ClassAdd("primary")
	file.Pack(ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(16), Pady: ztk.Ptr(16), PadyBottom: ztk.Ptr(0)})
	info.Pack(ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(16)})
	bar.Pack(ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(12), Pady: ztk.Ptr(12)})
	start.Pack(ztk.Pack{Side: ztk.SideLeft, Padx: ztk.Ptr(4)})
	stop.Pack(ztk.Pack{Side: ztk.SideLeft, Padx: ztk.Ptr(4)})
	ztk.Run()
}
