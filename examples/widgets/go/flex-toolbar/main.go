// The flex-toolbar example of docs/flex.md in Go: a toolbar with the flex command: a space that grows pushes the search field to the right end.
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
	ztk.Title("Toolbar")
	bar, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	bar.Pack(ztk.Pack{Fill: ztk.FillX})
	bar.FlexContainer(ztk.FlexBox{Gap: ztk.Ptr("8"), Padding: ztk.Ptr("8"), Align: ztk.Ptr("center")})
	newButton, _ := ztk.NewTtkButton(bar.Widget, ztk.TtkButtonOptions{Text: ztk.Ptr("New")})
	openButton, _ := ztk.NewTtkButton(bar.Widget, ztk.TtkButtonOptions{Text: ztk.Ptr("Open")})
	space, _ := ztk.NewFrame(bar.Widget, ztk.FrameOptions{})
	find, _ := ztk.NewTtkEntry(bar.Widget, ztk.TtkEntryOptions{Width: ztk.Ptr(12)})
	newButton.FlexItem(ztk.FlexItem{Shrink: ztk.Ptr(0.0)})
	openButton.FlexItem(ztk.FlexItem{Shrink: ztk.Ptr(0.0)})
	space.FlexItem(ztk.FlexItem{Grow: ztk.Ptr(1.0)})
	find.FlexItem(ztk.FlexItem{Basis: ztk.Ptr("120")})
	ztk.Run()
}
