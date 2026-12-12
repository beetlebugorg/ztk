// The flex-scroll example of docs/flex.md in Go: 40 rows in a column that scrolls, from the CSS of a frame.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"fmt"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	ztk.Title("Scroll")
	ztk.StyleAdd(`Frame.list { display: flex; flex-direction: column; overflow-y: auto; gap: 4px; padding: 8px; }
Frame.list > Label { padding: 10px; border: 1px solid var(--border); border-radius: 6px; }`)
	list, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	list.ClassAdd("list")
	list.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true)})
	for i := 1; i <= 40; i++ {
		ztk.NewLabel(list.Widget, ztk.LabelOptions{Text: ztk.Ptr(fmt.Sprintf("Row %d", i)), Anchor: ztk.AnchorW})
	}
	ztk.Run()
}
