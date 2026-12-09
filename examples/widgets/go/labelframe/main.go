// The labelframe example of docs/widgets/basic.md in Go.
// SPDX-License-Identifier: BSD-2-Clause
package main

import ztk "github.com/beetlebugorg/ztk/bindings/go"

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	ztk.Title("Printer tips")
	tip, _ := ztk.NewLabelframe(root, ztk.LabelframeOptions{Text: ztk.Ptr("Before you print"), Padx: ztk.Ptr(12), Pady: ztk.Ptr(8)})
	m, _ := ztk.NewMessage(tip.Widget, ztk.MessageOptions{Width: ztk.Ptr(280),
		Text: ztk.Ptr("Clean the bed with alcohol, and check that the filament turns freely on its spool. A first layer that sticks well saves the whole print.")})
	ok, _ := ztk.NewButton(root, ztk.ButtonOptions{Text: ztk.Ptr("Got it"), Command: func(ztk.Widget) {
		tip.Set(ztk.LabelframeOptions{Text: ztk.Ptr("Tip read")})
	}})
	m.Pack(ztk.Pack{Anchor: ztk.AnchorW})
	tip.Pack(ztk.Pack{Fill: ztk.FillX, Padx: ztk.Ptr(16), Pady: ztk.Ptr(16), PadyBottom: ztk.Ptr(8)})
	ok.Pack(ztk.Pack{Anchor: ztk.AnchorE, Padx: ztk.Ptr(16)})
	ztk.Run()
}
