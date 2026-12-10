// The radiobutton example of docs/widgets/toggles.md in Go.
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
	ztk.Title("Export image")
	ztk.StyleAdd("Label.muted { color: var(--muted); }")
	format, _ := ztk.Variable("PNG")
	quality, _ := ztk.Variable("Best")
	var sum ztk.Label
	show := func(ztk.Widget) {
		f, _ := format.Get()
		q, _ := quality.Get()
		sum.Set(ztk.LabelOptions{Text: ztk.Ptr(f + " · " + q)})
	}
	fmt, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	for _, f := range []string{"PNG", "JPEG", "WebP"} {
		r, _ := ztk.NewRadiobutton(fmt.Widget, ztk.RadiobuttonOptions{Text: ztk.Ptr(f), Variable: format, Value: ztk.Ptr(f),
			Indicatoron: ztk.Ptr(false), Command: show})
		r.Pack(ztk.Pack{Side: ztk.SideLeft})
	}
	fmt.Pack(ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(16), Pady: ztk.Ptr(16), PadyBottom: ztk.Ptr(8)})
	for _, q := range []string{"Draft", "Normal", "Best"} {
		r, _ := ztk.NewRadiobutton(root, ztk.RadiobuttonOptions{Text: ztk.Ptr(q), Variable: quality, Value: ztk.Ptr(q), Command: show})
		r.Pack(ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(16)})
	}
	sum, _ = ztk.NewLabel(root, ztk.LabelOptions{})
	sum.ClassAdd("muted")
	sum.Pack(ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(16), Pady: ztk.Ptr(8)})
	show(root)
	ztk.Run()
}
