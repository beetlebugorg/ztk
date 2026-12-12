// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import "testing"

func TestWord(t *testing.T) {
	for in, want := range map[string]string{
		"":             "{}",
		"note.md":      "note.md",
		"a b":          `a\ b`,
		"$x [y] {z}\n": `\$x\ \[y\]\ \{z\}\n`,
	} {
		if got := word(in); got != want {
			t.Errorf("word(%q) = %q, want %q", in, got, want)
		}
	}
}
