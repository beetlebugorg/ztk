// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

package ztk

import (
	"strconv"
	"strings"
)

// End is the index of the end of a listbox, for Insert, Delete, Item,
// Select, and See.
const End = -1

func index(i int) string {
	if i < 0 {
		return "end"
	}
	return strconv.Itoa(i)
}

// Insert inserts lines before the line at, or at the end with End.
func (l Listbox) Insert(at int, lines ...string) error {
	_, err := l.ui.Eval(append([]string{l.Path, "insert", index(at)}, lines...)...)
	return err
}

// Delete deletes the lines from first to last, both included.
func (l Listbox) Delete(first, last int) error {
	_, err := l.ui.Eval(l.Path, "delete", index(first), index(last))
	return err
}

// Size gives the count of lines.
func (l Listbox) Size() (int, error) {
	s, err := l.ui.Eval(l.Path, "size")
	if err != nil {
		return 0, err
	}
	return strconv.Atoi(s)
}

// Item gives the text of one line.
func (l Listbox) Item(at int) (string, error) {
	return l.ui.Eval(l.Path, "get", index(at))
}

// Selection gives the numbers of the selected lines, in order.
func (l Listbox) Selection() ([]int, error) {
	s, err := l.ui.Eval(l.Path, "curselection")
	if err != nil {
		return nil, err
	}
	var out []int
	for _, f := range strings.Fields(s) {
		n, err := strconv.Atoi(f)
		if err != nil {
			return nil, err
		}
		out = append(out, n)
	}
	return out, nil
}

// Select selects the lines from first to last too.
func (l Listbox) Select(first, last int) error {
	_, err := l.ui.Eval(l.Path, "selection", "set", index(first), index(last))
	return err
}

// ClearSelection clears the selection.
func (l Listbox) ClearSelection() error {
	_, err := l.ui.Eval(l.Path, "selection", "clear", "0", "end")
	return err
}

// See scrolls the list so that the line at shows.
func (l Listbox) See(at int) error {
	_, err := l.ui.Eval(l.Path, "see", index(at))
	return err
}
