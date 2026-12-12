// The canvas example of docs/widgets/canvas.md in Go.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"fmt"
	"strings"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	ztk.Title("Sprint board")
	c, _ := ztk.NewCanvas(root, ztk.CanvasOptions{Highlightthickness: ztk.Ptr(0)})
	c.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true)})
	notes := [][2]string{{"Fix the login bug", "#fde68a"}, {"Write the release notes", "#bfdbfe"}, {"Ship 1.2", "#bbf7d0"}}
	x := 16
	for i, note := range notes {
		tags := fmt.Sprintf("note note%d", i+1)
		c.CanvasCreateItem("rectangle", fmt.Sprintf("%d 48 %d 128", x, x+100), ztk.CanvasItem{Fill: ztk.Ptr(note[1]), Outline: ztk.Ptr(""), Tags: ztk.Ptr(tags)})
		id, _ := c.CanvasCreateItem("text", fmt.Sprintf("%d 58", x+10), ztk.CanvasItem{Text: ztk.Ptr(note[0]), Fill: ztk.Ptr("#1f2937"), Tags: ztk.Ptr(tags)})
		c.CanvasSetItem(id, "-width", "80")
		c.CanvasSetItem(id, "-anchor", "nw")
		x += 112
	}
	hint, _ := c.CanvasCreateItem("text", "16 24", ztk.CanvasItem{Text: ztk.Ptr("Drag a note")})
	c.CanvasSetItem(hint, "-anchor", "w")
	// The tag of the note under the pointer, such as "note2", and the
	// last place of the pointer.
	var tag string
	var lastX, lastY int
	c.CanvasBind("note", "<Button-1>", func(w ztk.Widget, e ztk.Event) {
		lastX, lastY = e.X, e.Y
		// The tags of an item are "note", its own tag, and "current".
		tags, _ := c.CanvasGettags("current")
		if f := strings.Fields(tags); len(f) > 1 {
			tag = f[1]
			c.CanvasRaise(tag)
		}
	})
	c.CanvasBind("note", "<B1-Motion>", func(w ztk.Widget, e ztk.Event) {
		c.CanvasMove(tag, e.X-lastX, e.Y-lastY)
		lastX, lastY = e.X, e.Y
	})
	ztk.Run()
}
