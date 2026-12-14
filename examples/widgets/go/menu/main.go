// The menu example of docs/widgets/menus.md in Go.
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
	ztk.Title("Sketch")
	ztk.StyleAdd("Label.muted { color: var(--muted); }")
	status, _ := ztk.Variable("Click File, press F10, or right-click")
	grid, _ := ztk.Variable(true)
	size, _ := ztk.Variable("Small")
	say := func(text string) func(ztk.Widget) {
		return func(ztk.Widget) { status.Set(text) }
	}
	plain := ztk.MenuOptions{Tearoff: ztk.Ptr(false)}
	bar, _ := ztk.NewMenu(root, plain)
	bar.Attach(root)
	file, _ := ztk.NewMenu(bar.Widget, plain)
	edit, _ := ztk.NewMenu(bar.Widget, plain)
	view, _ := ztk.NewMenu(bar.Widget, plain)
	for _, c := range []struct {
		label string
		menu  ztk.Menu
	}{{"File", file}, {"Edit", edit}, {"View", view}} {
		bar.MenuAdd("cascade", ztk.MenuEntry{Label: ztk.Ptr(c.label), Menu: ztk.Ptr(c.menu.Path), Underline: ztk.Ptr(0)})
	}
	file.MenuAdd("command", ztk.MenuEntry{Label: ztk.Ptr("New"), Accelerator: ztk.Ptr("Ctrl+N"), Command: say("New sketch")})
	file.MenuAdd("command", ztk.MenuEntry{Label: ztk.Ptr("Open..."), Accelerator: ztk.Ptr("Ctrl+O"), Command: say("Open a sketch")})
	file.AddSeparator()
	file.MenuAdd("command", ztk.MenuEntry{Label: ztk.Ptr("Close"), Accelerator: ztk.Ptr("Ctrl+W"), Command: say("Closed")})
	edit.MenuAdd("command", ztk.MenuEntry{Label: ztk.Ptr("Undo"), Accelerator: ztk.Ptr("Ctrl+Z"), Command: say("Undid the last stroke")})
	edit.MenuAdd("command", ztk.MenuEntry{Label: ztk.Ptr("Redo"), State: ztk.Ptr("disabled")})
	view.MenuAdd("checkbutton", ztk.MenuEntry{Label: ztk.Ptr("Show grid"), Variable: ztk.Ptr(grid.Name), Command: func(ztk.Widget) {
		if on, _ := grid.Get(); on {
			status.Set("Grid: 1")
		} else {
			status.Set("Grid: 0")
		}
	}})
	sized := func(ztk.Widget) {
		s, _ := size.Get()
		status.Set("Size: " + s)
	}
	for _, s := range []string{"Small", "Large"} {
		view.MenuAdd("radiobutton", ztk.MenuEntry{Label: ztk.Ptr(s), Variable: ztk.Ptr(size.Name), Value: ztk.Ptr(s), Command: sized})
	}
	mb, _ := ztk.NewMenubutton(root, ztk.MenubuttonOptions{Text: ztk.Ptr("Brush size"), Menu: ztk.Ptr(view.Path), Direction: ztk.Ptr("below")})
	label, _ := ztk.NewLabel(root, ztk.LabelOptions{Textvariable: status, Anchor: ztk.AnchorW})
	label.ClassAdd("muted")
	label.Pack(ztk.Pack{Side: ztk.SideBottom, Fill: ztk.FillX, Padx: ztk.Ptr(16), Pady: ztk.Ptr(8)})
	mb.Pack(ztk.Pack{Anchor: ztk.AnchorNw, Padx: ztk.Ptr(16), Pady: ztk.Ptr(16)})
	// A right click shows the Edit menu at the pointer.
	root.Bind("<Button-3>", func(w ztk.Widget, e ztk.Event) { edit.Popup(e.XRoot, e.YRoot) })
	ztk.Run()
}
