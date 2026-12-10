// The tooltip example of docs/widgets/basic.md in Go.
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
	ztk.Title("Editor")
	ztk.StyleAdd("Label.muted { color: var(--muted); }")
	status, _ := ztk.Variable("Point at a button to see its tip.")
	tools, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	for _, t := range []struct{ text, tip, done string }{
		{"Save", "Save the document (Ctrl+S)", "Saved"},
		{"Share", "Copy a link to the document", "Link copied"},
		{"Print", "Print on the default printer", "Sent to the printer"},
	} {
		done := t.done
		b, _ := ztk.NewButton(tools.Widget, ztk.ButtonOptions{Text: ztk.Ptr(t.text), Command: func(ztk.Widget) { status.Set(done) }})
		b.Tooltip(t.tip)
		b.Pack(ztk.Pack{Side: ztk.SideLeft, Padx: ztk.Ptr(4)})
	}
	s, _ := ztk.NewLabel(root, ztk.LabelOptions{Textvariable: status})
	s.ClassAdd("muted")
	tools.Pack(ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(12), Pady: ztk.Ptr(12)})
	s.Pack(ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(16)})
	ztk.Run()
}
