// The shortcut example of docs/commands/shortcut.md in Go.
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
	status, _ := ztk.Variable("Press a key")
	actions := []struct{ name, keys, label string }{
		{"undo", "Primary+Z", "Undo"},
		{"redo", "Shift+Primary+Z Primary+Y", "Redo"},
		{"delete", "Delete", "Delete"},
	}
	// The menu and the button run the action of the table.
	invoke := func(name string) func(ztk.Widget) {
		return func(ztk.Widget) { ztk.ShortcutInvoke(name) }
	}
	plain := ztk.MenuOptions{Tearoff: ztk.Ptr(false)}
	bar, _ := ztk.NewMenu(root, plain)
	menu, _ := ztk.NewMenu(bar.Widget, plain)
	bar.MenuAdd("cascade", ztk.MenuEntry{Label: ztk.Ptr("Edit"), Menu: ztk.Ptr(menu.Path)})
	for _, a := range actions {
		label := a.label
		ztk.ShortcutAdd(a.name, a.keys, ztk.Shortcut{Label: ztk.Ptr(label)})
		ztk.ShortcutCommand(a.name, func(ztk.Widget) { status.Set(label) })
		acc, _ := ztk.ShortcutAccelerator(a.name)
		menu.MenuAdd("command", ztk.MenuEntry{Label: ztk.Ptr(label), Accelerator: ztk.Ptr(acc), Command: invoke(a.name)})
	}
	bar.Attach(root)
	b, _ := ztk.NewTtkButton(root, ztk.TtkButtonOptions{Text: ztk.Ptr("Undo"), Command: invoke("undo")})
	tip, _ := ztk.ShortcutTip("undo")
	b.Tooltip(tip)
	label, _ := ztk.NewTtkLabel(root, ztk.TtkLabelOptions{Textvariable: status})
	b.Pack(ztk.Pack{Padx: ztk.Ptr(12), Pady: ztk.Ptr(12)})
	label.Pack(ztk.Pack{Padx: ztk.Ptr(12), Pady: ztk.Ptr(12)})
	root.ShortcutBind()
	ztk.Run()
}
