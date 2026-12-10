// The panedwindow example of docs/widgets/panes.md in Go.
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
	ztk.Title("Mail")
	p, _ := ztk.NewPanedwindow(root, ztk.PanedwindowOptions{})
	folders, _ := ztk.NewListbox(p.Widget, ztk.ListboxOptions{Width: ztk.Ptr(8), Activestyle: ztk.Ptr("none")})
	for _, f := range []string{"Inbox", "Drafts", "Sent", "Archive"} {
		folders.TextInsert("end", f)
	}
	folders.ListboxSetSelection("0", "0")
	folders.ClassAdd("sidebar")
	right, _ := ztk.NewTtkPanedwindow(p.Widget, ztk.TtkPanedwindowOptions{Orient: ztk.Ptr("vertical")})
	list, _ := ztk.NewListbox(right.Widget, ztk.ListboxOptions{Height: ztk.Ptr(3)})
	for _, m := range []string{"Lunch on Friday?", "Your invoice for November", "Build 412 passed"} {
		list.TextInsert("end", m)
	}
	list.ListboxSetSelection("0", "0")
	body, _ := ztk.NewMessage(right.Widget, ztk.MessageOptions{Width: ztk.Ptr(220),
		Text: ztk.Ptr("Lunch on Friday at noon? Drag a sash to resize the panes.")})
	right.PanedwindowAdd(list.Widget, ztk.PaneAdd{Weight: ztk.Ptr(1)})
	right.PanedwindowAdd(body.Widget, ztk.PaneAdd{Weight: ztk.Ptr(2)})
	p.PanedwindowAdd(folders.Widget, ztk.PaneAdd{Stretch: ztk.StretchNever})
	p.PanedwindowAdd(right.Widget, ztk.PaneAdd{Stretch: ztk.StretchAlways})
	p.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true), Padx: ztk.Ptr(8), Pady: ztk.Ptr(8)})
	ztk.Run()
}
