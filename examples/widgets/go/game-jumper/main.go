// The game-jumper example of docs/game-loop.md in Go: a ball that jumps
// on a key or a tap, with the best count of jumps in a save.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"fmt"
	"strconv"
	"strings"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

// The step of the game in seconds: the loop runs 60 steps in each second.
const dt = 1.0 / 60.0

// field gives the value of a key of a dict with no spaces in its values.
func field(dict, key string) string {
	f := strings.Fields(dict)
	for i := 0; i+1 < len(f); i += 2 {
		if f[i] == key {
			return f[i+1]
		}
	}
	return ""
}

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	c, _ := ztk.NewCanvas(root, ztk.CanvasOptions{Width: ztk.Ptr(320), Height: ztk.Ptr(180), Background: ztk.Ptr("#101820"), Highlightthickness: ztk.Ptr(0)})
	c.Pack(ztk.Pack{})
	c.CanvasCreateItem("rectangle", "0 170 320 180", ztk.CanvasItem{Fill: ztk.Ptr("#3b4456"), Width: ztk.Ptr(0)})
	c.CanvasCreateItem("oval", "150 60 170 80", ztk.CanvasItem{Fill: ztk.Ptr("#ffe27a"), Width: ztk.Ptr(0), Tags: ztk.Ptr("ball")})
	c.CanvasCreateItem("text", "8 8", ztk.CanvasItem{Fill: ztk.Ptr("white"), Tags: ztk.Ptr("score")})
	c.CanvasSetItem("score", "-anchor", "nw")
	c.CanvasCreateItem("text", "312 8", ztk.CanvasItem{Fill: ztk.Ptr("#8a93a6"), Tags: ztk.Ptr("frames")})
	c.CanvasSetItem("frames", "-anchor", "ne")
	ztk.GameAction("jump", ztk.ActionSources{Keys: ztk.Ptr("space Up"), Touch: ztk.Ptr("tap")})
	root.GameView(ztk.GameView{Fit: ztk.Ptr("letterbox")})
	saved, _ := ztk.GameLoad("jumper", "best 0")
	best, _ := strconv.Atoi(field(saved, "best"))
	// The top left corner of the ball; the program keeps it.
	x, y, vy, jumps := 150.0, 60.0, 0.0, 0
	ztk.GameLoop(func(ztk.Widget) {
		if pressed, _ := ztk.GamePressed("jump"); pressed {
			vy = -260
			jumps++
		}
		vy += 700 * dt
		x += 40 * dt
		y += vy * dt
		if y+20 > 170 {
			y, vy = 150, 0
		}
		if x > 320 {
			x -= 340
			if jumps > best {
				best = jumps
				ztk.GameSave("jumper", fmt.Sprintf("best %d", best))
			}
			jumps = 0
		}
		c.CanvasCoords("ball", fmt.Sprintf("%v %v %v %v", x, y, x+20, y+20))
		c.CanvasSetItem("score", "-text", fmt.Sprintf("jumps %d  best %d", jumps, best))
	}, ztk.LoopOptions{Rate: ztk.Ptr(60)})
	ztk.GameDraw(func(ztk.Widget) {
		info, _ := ztk.GameInfo()
		c.CanvasSetItem("frames", "-text", "frame "+field(info, "frames"))
	})
	ztk.Run()
}
