// The notebook example of docs/widgets/panes.md in Go.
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
	ztk.Title("Preferences")
	n, _ := ztk.NewNotebook(root, ztk.NotebookOptions{})
	var pages []ztk.Frame
	for _, title := range []string{"General", "Network", "Advanced"} {
		p, _ := ztk.NewFrame(n.Widget, ztk.FrameOptions{Padx: ztk.Ptr(16), Pady: ztk.Ptr(12)})
		n.Add(p.Widget, ztk.NotebookTabOptions{Text: ztk.Ptr(title), Underline: ztk.Ptr(int64(0))})
		pages = append(pages, p)
	}
	for i, text := range []string{"Open at login", "Show in the menu bar", "Play sounds"} {
		v, _ := ztk.Variable(i == 0)
		c, _ := ztk.NewCheckbutton(pages[0].Widget, ztk.CheckbuttonOptions{Text: ztk.Ptr(text), Variable: v})
		c.ClassAdd("switch")
		c.Pack(ztk.Pack{Anchor: ztk.AnchorW, Pady: ztk.Ptr(4)})
	}
	proxy, _ := ztk.Variable("none")
	for _, v := range [][2]string{{"none", "No proxy"}, {"system", "Use the system proxy"}} {
		r, _ := ztk.NewRadiobutton(pages[1].Widget, ztk.RadiobuttonOptions{Text: ztk.Ptr(v[1]), Variable: proxy, Value: ztk.Ptr(v[0])})
		r.Pack(ztk.Pack{Anchor: ztk.AnchorW, Pady: ztk.Ptr(4)})
	}
	n.SetTab(pages[2].Widget, ztk.NotebookTabOptions{State: ztk.Ptr(ztk.NotebookTabStateDisabled)})
	n.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true), Padx: ztk.Ptr(8), Pady: ztk.Ptr(8)})
	ztk.Run()
}
