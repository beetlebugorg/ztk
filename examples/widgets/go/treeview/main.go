// The treeview example of docs/widgets/tree.md in Go.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"fmt"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

// A file of the tree: its name, its size, and the date of its change.
type file struct{ name, size, date string }

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	root := ztk.Root()
	ztk.Title("Files")
	ztk.StyleAdd("Label.muted { color: var(--muted); }")
	t, _ := ztk.NewTreeview(root, ztk.TreeviewOptions{Columns: ztk.Ptr("size modified"), Height: ztk.Ptr(6)})
	for _, h := range [][2]string{{"#0", "Name"}, {"size", "Size"}, {"modified", "Modified"}} {
		t.TreeviewSetHeading(h[0], "-text", h[1])
		t.TreeviewSetHeading(h[0], "-anchor", "w")
	}
	t.TreeviewSetColumn("#0", "-width", "150")
	t.TreeviewSetColumn("size", "-width", "70")
	t.TreeviewSetColumn("size", "-anchor", "e")
	t.TreeviewSetColumn("modified", "-width", "90")
	// The file of each id of the treeview.
	files := map[string]file{}
	add := func(parent string, f file) string {
		id, _ := t.TreeviewInsert(parent, "end", ztk.TreeItem{Text: ztk.Ptr(f.name), Values: ztk.Ptr(fmt.Sprintf("{%s} %s", f.size, f.date))})
		files[id] = f
		return id
	}
	docs, _ := t.TreeviewInsert("", "end", ztk.TreeItem{Text: ztk.Ptr("Documents"), Open: ztk.Ptr(true)})
	report := add(docs, file{"Report.pdf", "1.2 MB", "2026-11-24"})
	add(docs, file{"Budget.ods", "88 KB", "2026-11-20"})
	pics, _ := t.TreeviewInsert("", "end", ztk.TreeItem{Text: ztk.Ptr("Pictures"), Values: ztk.Ptr("{} 2026-11-18")})
	add(pics, file{"beach.png", "2.4 MB", "2026-11-18"})
	add("", file{"notes.txt", "4 KB", "Today"})
	info, _ := ztk.NewLabel(root, ztk.LabelOptions{})
	info.ClassAdd("muted")
	t.Bind("<<TreeviewSelect>>", func(w ztk.Widget, e ztk.Event) {
		row, _ := t.TreeviewGetSelection()
		if f, ok := files[row]; ok {
			info.Set(ztk.LabelOptions{Text: ztk.Ptr(f.name + "  " + f.size)})
		}
	})
	info.Pack(ztk.Pack{Side: ztk.SideBottom, Anchor: ztk.AnchorW, Padx: ztk.Ptr(16), Pady: ztk.Ptr(0), PadyBottom: ztk.Ptr(8)})
	t.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true), Padx: ztk.Ptr(8), Pady: ztk.Ptr(8)})
	t.TreeviewSetSelection(report)
	t.Focus()
	ztk.Run()
}
