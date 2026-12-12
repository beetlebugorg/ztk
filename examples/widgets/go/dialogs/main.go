// The dialogs example of docs/widgets/dialogs.md in Go: a message box and
// a color chooser from the commands of two buttons.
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
	ztk.Title("Draft.txt")
	ztk.Toplevel{Widget: root}.Set(ztk.ToplevelOptions{Padx: ztk.Ptr(16), Pady: ztk.Ptr(16)})
	banner, _ := ztk.NewFrame(root, ztk.FrameOptions{Padx: ztk.Ptr(12), Pady: ztk.Ptr(8)})
	l, _ := ztk.NewLabel(banner.Widget, ztk.LabelOptions{Text: ztk.Ptr("Your changes are not saved.")})
	l.Pack(ztk.Pack{Anchor: ztk.AnchorW})
	banner.ClassAdd("banner")
	closeButton, _ := ztk.NewButton(root, ztk.ButtonOptions{Text: ztk.Ptr("Close…"), Command: func(ztk.Widget) {
		r, err := ztk.NewMessageBox(ztk.MessageBox{Message: ztk.Ptr("Save the changes?"),
			Detail: ztk.Ptr("The changes are lost when you close the window."), Type: ztk.Ptr("yesnocancel"), Icon: ztk.Ptr("question")})
		if err != nil {
			return
		}
		switch r {
		case "yes":
			ztk.NewToast("Saved", ztk.Toast{})
		case "no":
			ztk.NewToast("Not saved", ztk.Toast{})
		}
	}})
	colorButton, _ := ztk.NewButton(root, ztk.ButtonOptions{Text: ztk.Ptr("Banner color…"), Command: func(ztk.Widget) {
		c, err := ztk.NewChooseColor(ztk.ChooseColor{Initialcolor: ztk.Ptr("#2563eb")})
		if err == nil && c != "" {
			banner.Set(ztk.FrameOptions{Background: ztk.Ptr(c)})
		}
	}})
	closeButton.ClassAdd("primary")
	banner.Pack(ztk.Pack{Fill: ztk.FillX, Pady: ztk.Ptr(0), PadyBottom: ztk.Ptr(12)})
	for _, b := range []ztk.Button{closeButton, colorButton} {
		b.Pack(ztk.Pack{Side: ztk.SideLeft, Anchor: ztk.AnchorN, Padx: ztk.Ptr(0), PadxRight: ztk.Ptr(8)})
	}
	ztk.Run()
}
