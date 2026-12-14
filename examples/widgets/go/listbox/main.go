// The listbox example of docs/widgets/listbox.md in Go.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"strconv"
	"strings"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	ztk.Title("Mail")
	boxes := []string{"Inbox", "Drafts", "Sent", "Archive"}
	mail := [][]string{
		{"Lunch on Friday?", "Your invoice for November", "Build 412 passed"},
		{"Re: the new logo"},
		{},
		{"Trip photos", "Tickets for Lisbon", "Welcome to the team"},
	}
	side, _ := ztk.NewListbox(root, ztk.ListboxOptions{Width: ztk.Ptr(8), Activestyle: ztk.Ptr("none"),
		Exportselection: ztk.Ptr(false)})
	for _, b := range boxes {
		side.ListboxInsert("end", b)
	}
	side.ClassAdd("sidebar")
	var list ztk.Listbox
	var sb ztk.Scrollbar
	list, _ = ztk.NewListbox(root, ztk.ListboxOptions{Emptytext: ztk.Ptr("No messages"),
		Yscrollcommand: func(w ztk.Widget, first, last float64) { sb.ScrollbarSetView(first, last) }})
	sb, _ = ztk.NewScrollbar(root, ztk.ScrollbarOptions{Command: func(w ztk.Widget, v ztk.View) {
		if v.Action == ztk.ViewActionMoveto {
			list.ListboxYviewMoveto(v.Fraction)
		} else {
			list.ListboxYviewScroll(v.Number, v.What)
		}
	}})
	// A new box in the side list shows its mail.
	pick := func(ztk.Widget, ztk.Event) {
		s, _ := side.ListboxGetSelection()
		i, err := strconv.Atoi(strings.Fields(s + " x")[0])
		if err != nil {
			return
		}
		list.ListboxDelete("0", "end")
		for _, m := range mail[i] {
			list.ListboxInsert("end", m)
		}
	}
	side.Bind("<<ListboxSelect>>", pick)
	side.ListboxSetSelection("0", "0")
	pick(side.Widget, ztk.Event{})
	side.Pack(ztk.Pack{Side: ztk.SideLeft, Fill: ztk.FillY, Padx: ztk.Ptr(8), Pady: ztk.Ptr(8)})
	sb.Pack(ztk.Pack{Side: ztk.SideRight, Fill: ztk.FillY, Pady: ztk.Ptr(8)})
	list.Pack(ztk.Pack{Side: ztk.SideLeft, Fill: ztk.FillBoth, Expand: ztk.Ptr(true), Pady: ztk.Ptr(8)})
	ztk.Run()
}
