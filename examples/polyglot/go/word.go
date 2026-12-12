// The quoting of a word of Tcl for the Go extension of the polyglot
// project, in a file of its own, so that `go test` runs it on the host
// with no SDK (the SDK builds only for wasip1).
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

package main

import "strings"

// word quotes s as one word of a Tcl script: a backslash before each
// character that Tcl substitutes or that ends a word.
func word(s string) string {
	var b strings.Builder
	for _, r := range s {
		switch r {
		case '\n':
			b.WriteString(`\n`)
		case '\t':
			b.WriteString(`\t`)
		case '\r':
			b.WriteString(`\r`)
		case '\\', '$', '[', ']', '{', '}', '"', ';', ' ':
			b.WriteByte('\\')
			b.WriteRune(r)
		default:
			b.WriteRune(r)
		}
	}
	if b.Len() == 0 {
		return "{}"
	}
	return b.String()
}
