// The checkbutton example of docs/widgets/toggles.md in Go.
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
	ztk.Title("Backup")
	on, _ := ztk.Variable(true)
	nightly, _ := ztk.NewCheckbutton(root, ztk.CheckbuttonOptions{Text: ztk.Ptr("Back up every night"), Variable: on})
	nightly.ClassAdd("switch")
	var folders []*ztk.Var[bool]
	var all ztk.Checkbutton
	// All folders turns each folder on or off.
	setAll := func(ztk.Widget) {
		v, _ := all.GetValue()
		for _, f := range folders {
			f.Set(v == ztk.CheckbuttonTristateOn)
		}
	}
	// All folders shows on, off, or mixed from the count of the folders.
	count := func(ztk.Widget) {
		n := 0
		for _, f := range folders {
			if v, _ := f.Get(); v {
				n++
			}
		}
		v := ztk.CheckbuttonTristateMixed
		if n == 0 {
			v = ztk.CheckbuttonTristateOff
		} else if n == len(folders) {
			v = ztk.CheckbuttonTristateOn
		}
		all.SetValue(v)
	}
	allVar, _ := ztk.Variable(false)
	all, _ = ztk.NewCheckbutton(root, ztk.CheckbuttonOptions{Text: ztk.Ptr("All folders"), Variable: allVar, Command: setAll})
	top := ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(16), Pady: ztk.Ptr(16), PadyBottom: ztk.Ptr(4)}
	nightly.Pack(top)
	all.Pack(top)
	for i, name := range []string{"Documents", "Photos", "Music"} {
		f, _ := ztk.Variable(i != 2)
		folders = append(folders, f)
		c, _ := ztk.NewCheckbutton(root, ztk.CheckbuttonOptions{Text: ztk.Ptr(name), Variable: f, Command: count})
		c.Pack(ztk.Pack{Anchor: ztk.AnchorW, Padx: ztk.Ptr(40), PadxRight: ztk.Ptr(16)})
	}
	count(root)
	ztk.Run()
}
