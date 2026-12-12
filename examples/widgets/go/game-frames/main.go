// The game-frames example of docs/game-loop.md in Go: one ball moves in
// each step of the game, the other in each frame of the display.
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

// field gives the value of a key of the dict of `game info`.
func field(info, key string) string {
	f := strings.Fields(info)
	for i := 0; i+1 < len(f); i += 2 {
		if f[i] == key {
			return f[i+1]
		}
	}
	return ""
}

func wrap(x float64) float64 {
	if x > 320 {
		return x - 336
	}
	return x
}

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	c, _ := ztk.NewCanvas(root, ztk.CanvasOptions{Width: ztk.Ptr(320), Height: ztk.Ptr(120), Background: ztk.Ptr("#101820"), Highlightthickness: ztk.Ptr(0)})
	c.Pack(ztk.Pack{})
	c.CanvasCreateItem("oval", "0 34 16 50", ztk.CanvasItem{Fill: ztk.Ptr("#ffe27a"), Width: ztk.Ptr(0), Tags: ztk.Ptr("step")})
	c.CanvasCreateItem("oval", "0 76 16 92", ztk.CanvasItem{Fill: ztk.Ptr("#7ad7ff"), Width: ztk.Ptr(0), Tags: ztk.Ptr("frame")})
	c.CanvasCreateItem("text", "8 8", ztk.CanvasItem{Fill: ztk.Ptr("white"), Tags: ztk.Ptr("hud")})
	c.CanvasSetItem("hud", "-anchor", "nw")
	bar, _ := ztk.NewTtkFrame(root, ztk.TtkFrameOptions{Padding: ztk.Ptr("6")})
	bar.Pack(ztk.Pack{Fill: ztk.FillX})
	scale, _ := ztk.Variable("1")
	for _, s := range [][2]string{{"0", "Stop"}, {"0.5", "Half"}, {"1", "Normal"}, {"2", "Twice"}} {
		r, _ := ztk.NewTtkRadiobutton(bar.Widget, ztk.TtkRadiobuttonOptions{Text: ztk.Ptr(s[1]), Variable: scale, Value: ztk.Ptr(s[0]),
			Command: func(ztk.Widget) {
				v, _ := scale.Get()
				if f, err := strconv.ParseFloat(v, 64); err == nil {
					ztk.GameSetScale(f)
				}
			}})
		r.Pack(ztk.Pack{Side: ztk.SideLeft, Padx: ztk.Ptr(4)})
	}
	// The left edges of the two balls; the program keeps them.
	var stepX, frameX float64
	place := func(tag string, x, y float64) {
		c.CanvasCoords(tag, fmt.Sprintf("%v %v %v %v", x, y, x+16, y+16))
	}
	ztk.GameLoop(func(ztk.Widget) {
		stepX = wrap(stepX + 60*dt)
		place("step", stepX, 34)
	}, ztk.LoopOptions{Rate: ztk.Ptr(60)})
	ztk.GameDraw(func(ztk.Widget) {
		frameX = wrap(frameX + 1)
		place("frame", frameX, 76)
		info, _ := ztk.GameInfo()
		c.CanvasSetItem("hud", "-text", fmt.Sprintf("frame %s  step %s  dropped %s", field(info, "frames"), field(info, "time"), field(info, "dropped")))
	})
	ztk.Run()
}
