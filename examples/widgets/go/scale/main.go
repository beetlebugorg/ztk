// The scale example of docs/widgets/range.md in Go.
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
	ztk.Title("Sound")
	ztk.Toplevel{Widget: root}.Set(ztk.ToplevelOptions{Padx: ztk.Ptr(16), Pady: ztk.Ptr(16)})
	vol, _ := ztk.Variable(40.0)
	shown, _ := ztk.Variable("40")
	vol.Watch(func(ztk.Widget) {
		v, _ := vol.Get()
		shown.Set(fmt.Sprint(int(v)))
	})
	mute, _ := ztk.Variable(false)
	l, _ := ztk.NewLabel(root, ztk.LabelOptions{Text: ztk.Ptr("Volume")})
	v, _ := ztk.NewLabel(root, ztk.LabelOptions{Textvariable: shown})
	s, _ := ztk.NewScale(root, ztk.ScaleOptions{Orient: ztk.OrientHorizontal, From: ztk.Ptr(0.0), To: ztk.Ptr(100.0),
		Variable: vol, Tickinterval: ztk.Ptr(25.0), Showvalue: ztk.Ptr(false)})
	m, _ := ztk.NewCheckbutton(root, ztk.CheckbuttonOptions{Text: ztk.Ptr("Mute"), Variable: mute, Command: func(ztk.Widget) {
		on, _ := mute.Get()
		state := ztk.StateNormal
		if on {
			state = ztk.StateDisabled
		}
		s.Set(ztk.ScaleOptions{State: state})
	}})
	m.ClassAdd("switch")
	l.Grid(ztk.Grid{Row: ztk.Ptr(0), Column: ztk.Ptr(0), Sticky: ztk.Ptr("w")})
	v.Grid(ztk.Grid{Row: ztk.Ptr(0), Column: ztk.Ptr(1), Sticky: ztk.Ptr("e")})
	s.Grid(ztk.Grid{Row: ztk.Ptr(1), Column: ztk.Ptr(0), Columnspan: ztk.Ptr(2), Sticky: ztk.Ptr("ew"), Pady: ztk.Ptr(8)})
	m.Grid(ztk.Grid{Row: ztk.Ptr(2), Column: ztk.Ptr(0), Columnspan: ztk.Ptr(2), Sticky: ztk.Ptr("w")})
	root.GridSetColumn(0, ztk.GridLine{Weight: ztk.Ptr(1)})
	ztk.Run()
}
