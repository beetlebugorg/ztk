// The document example of docs/commands/document.md in Go.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"os"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	title, _ := ztk.NewLabel(root, ztk.LabelOptions{Anchor: ztk.AnchorW})
	bar, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	for _, b := range []struct {
		label string
		run   func(ztk.Widget)
	}{
		{"New", func(ztk.Widget) { ztk.DocumentNew("doc") }},
		{"Open…", func(ztk.Widget) { ztk.DocumentOpen("doc", "") }},
		{"Save", func(ztk.Widget) { ztk.DocumentSave("doc") }},
	} {
		w, _ := ztk.NewButton(bar.Widget, ztk.ButtonOptions{Text: ztk.Ptr(b.label), Command: b.run})
		w.Pack(ztk.Pack{Side: ztk.SideLeft, Padx: ztk.Ptr(0), PadxRight: ztk.Ptr(6)})
	}
	text, _ := ztk.NewText(root, ztk.TextOptions{Width: ztk.Ptr(30), Height: ztk.Ptr(5), Undo: ztk.Ptr(true)})
	top := ztk.Pack{Fill: ztk.FillX, Padx: ztk.Ptr(8), Pady: ztk.Ptr(8), PadyBottom: ztk.Ptr(0)}
	title.Pack(top)
	bar.Pack(top)
	text.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true), Padx: ztk.Ptr(8), Pady: ztk.Ptr(8)})
	// The label shows the title of the window, which the document sets.
	showTitle := func(ztk.Widget) {
		t, _ := root.WmGetTitle()
		title.Set(ztk.LabelOptions{Text: ztk.Ptr(t)})
	}
	// History: each edit, undo, and redo of the text sets the modified state.
	ztk.DocumentCreate("doc", ztk.DocumentOptions{App: ztk.Ptr("Notes"), Filetypes: ztk.Ptr("{Text .txt}"),
		Defaultextension: ztk.Ptr(".txt"), History: &text.Widget})
	ztk.DocumentSetReadCommand("doc", func(w ztk.Widget, path string) {
		data, err := os.ReadFile(path)
		if err != nil {
			return
		}
		text.TextReplace("1.0", "end", string(data))
		text.TextEditReset()
	})
	ztk.DocumentSetWriteCommand("doc", func(w ztk.Widget, path string) {
		s, err := text.TextGet("1.0", "end-1c")
		if err == nil {
			os.WriteFile(path, []byte(s), 0o644)
		}
	})
	ztk.DocumentSetNewCommand("doc", func(ztk.Widget) {
		text.TextDelete("1.0", "end")
		text.TextEditReset()
	})
	ztk.DocumentSetChangedCommand("doc", showTitle)
	showTitle(root)
	ztk.Run()
}
