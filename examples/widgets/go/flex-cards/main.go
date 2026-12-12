// The flex-cards example of docs/flex.md in Go: six cards that wrap, from the CSS of a frame.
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
	ztk.Title("Cards")
	ztk.StyleAdd(`Frame.cards { display: flex; flex-wrap: wrap; align-content: flex-start; gap: 8px; padding: 8px; }
Frame.cards > Label { flex: 1 1 100px; padding: 12px; border: 1px solid var(--border); border-radius: 8px; }`)
	cards, _ := ztk.NewFrame(root, ztk.FrameOptions{})
	cards.ClassAdd("cards")
	cards.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true)})
	for _, planet := range []string{"Mercury", "Venus", "Earth", "Mars", "Jupiter", "Saturn"} {
		ztk.NewLabel(cards.Widget, ztk.LabelOptions{Text: ztk.Ptr(planet)})
	}
	ztk.Run()
}
