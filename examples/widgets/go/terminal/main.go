// The terminal example of docs/widgets/terminal.md in Go: the shell of
// ztcl in a terminal widget.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import ztk "github.com/beetlebugorg/ztk/bindings/go"

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	ztk.Title("ztcl shell")
	t, _ := ztk.NewTerminal(ztk.Root(), ztk.TerminalOptions{Shell: ztk.Ptr(true), Width: ztk.Ptr(60), Height: ztk.Ptr(14)})
	t.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true)})
	t.Focus()
	ztk.Run()
}
