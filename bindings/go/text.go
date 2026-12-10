// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

package ztk

// A place in a Text is an index of Tk: "1.0" is the first character,
// "end" the end, "end-1c" the last character, and "insert" the cursor.

// Insert inserts s at the index at.
func (x Text) Insert(at, s string) error {
	_, err := x.ui.Eval(x.Path, "insert", at, s)
	return err
}

// Delete deletes the characters from from to before to.
func (x Text) Delete(from, to string) error {
	_, err := x.ui.Eval(x.Path, "delete", from, to)
	return err
}

// Range gives the characters from from to before to.
func (x Text) Range(from, to string) (string, error) {
	return x.ui.Eval(x.Path, "get", from, to)
}

// Content gives the whole text, with no newline at the end.
func (x Text) Content() (string, error) {
	return x.Range("1.0", "end-1c")
}

// SetContent replaces the whole text with s.
func (x Text) SetContent(s string) error {
	if err := x.Delete("1.0", "end"); err != nil {
		return err
	}
	return x.Insert("end", s)
}

// See scrolls the text so that the index at shows.
func (x Text) See(at string) error {
	_, err := x.ui.Eval(x.Path, "see", at)
	return err
}
