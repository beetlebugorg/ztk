// The entry example of docs/widgets/entry.md in Go.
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
	ztk.Title("Sign in")
	ztk.StyleAdd("Label.muted { color: var(--muted); }")
	email, _ := ztk.Variable("ada@example.com")
	status, _ := ztk.Variable("")
	ztk.Toplevel{Widget: root}.Set(ztk.ToplevelOptions{Padx: ztk.Ptr(16), Pady: ztk.Ptr(16)})
	le, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("Email")})
	e, _ := ztk.NewEntry(root, ztk.EntryOptions{Textvariable: email, Width: ztk.Ptr(24)})
	lp, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("Password")})
	pw, _ := ztk.NewEntry(root, ztk.EntryOptions{Show: ztk.Ptr("•"), Width: ztk.Ptr(24), Placeholder: ztk.Ptr("8 characters or more")})
	signIn, _ := ztk.NewButton(root, ztk.ButtonOptions{Text: ztk.Ptr("Sign in"), Command: func(ztk.Widget) {
		who, _ := email.Get()
		status.Set("Signed in as " + who)
	}})
	signIn.ClassAdd("primary")
	s, _ := ztk.NewLabel(root, ztk.LabelOptions{Textvariable: status})
	s.ClassAdd("muted")
	le.Grid(ztk.Grid{Row: ztk.Ptr(0), Column: ztk.Ptr(0), Sticky: ztk.Ptr("e"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(4)})
	e.Grid(ztk.Grid{Row: ztk.Ptr(0), Column: ztk.Ptr(1), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(4)})
	lp.Grid(ztk.Grid{Row: ztk.Ptr(1), Column: ztk.Ptr(0), Sticky: ztk.Ptr("e"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(4)})
	pw.Grid(ztk.Grid{Row: ztk.Ptr(1), Column: ztk.Ptr(1), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(4)})
	signIn.Grid(ztk.Grid{Row: ztk.Ptr(2), Column: ztk.Ptr(1), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(8), Pady: ztk.Ptr(8)})
	s.Grid(ztk.Grid{Row: ztk.Ptr(3), Column: ztk.Ptr(1), Sticky: ztk.Ptr("w"), Padx: ztk.Ptr(8)})
	ztk.Run()
}
