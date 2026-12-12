// The flex-page example of docs/flex.md in Go: a header, three columns, and a footer, from the CSS of two frames.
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
	ztk.Title("Page")
	ztk.StyleAdd(`Frame.page { display: flex; flex-direction: column; }
Frame.page > Label { padding: 8px; background-color: var(--accent); color: var(--accent-fg); }
Frame.middle { display: flex; flex: 1; gap: 8px; padding: 8px; }
Frame.middle > Label { width: 80px; border: 1px solid var(--border); border-radius: 6px; }
Frame.middle > Label.main { flex: 1; }`)
	page, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	page.ClassAdd("page")
	page.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true)})
	ztk.NewLabel(page.Widget, ztk.LabelOptions{Text: ztk.Ptr("Header")})
	middle, _ := ztk.NewFrame(page.Widget, ztk.FrameOptions{})
	middle.ClassAdd("middle")
	ztk.NewLabel(middle.Widget, ztk.LabelOptions{Text: ztk.Ptr("Nav")})
	content, _ := ztk.NewLabel(middle.Widget, ztk.LabelOptions{Text: ztk.Ptr("Content")})
	content.ClassAdd("main")
	ztk.NewLabel(middle.Widget, ztk.LabelOptions{Text: ztk.Ptr("Side")})
	ztk.NewLabel(page.Widget, ztk.LabelOptions{Text: ztk.Ptr("Footer")})
	ztk.Run()
}
