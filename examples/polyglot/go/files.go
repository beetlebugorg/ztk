// The Go extension of the polyglot project: the commands ::go::open,
// ::go::save, and ::go::files. The build of the project compiles the
// package to WebAssembly (GOOS=wasip1), and init registers the commands
// at the start (ztcl#2379). The files are those of the interpreter: the
// WASI file system of ztcl follows its capability file and its root, so
// os.ReadFile reads what `open` of the script can read. Each command
// calls back into Tcl: open gives the text to app::loaded, and save gives
// a line to app::status.
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/beetlebugorg/ztcl/sdk/go/ztcl"
)

func init() {
	ztcl.Command("open", open)
	ztcl.Command("save", save)
	ztcl.Command("files", files)
}

// open PATH reads a file and gives its text to the script.
func open(args []string) (string, error) {
	if len(args) != 1 {
		return "", fmt.Errorf(`wrong # args: should be "go::open path"`)
	}
	b, err := os.ReadFile(args[0])
	if err != nil {
		return "", err
	}
	// The call back into Tcl.
	if _, err := ztcl.Eval("app::loaded " + word(args[0]) + " " + word(string(b))); err != nil {
		return "", err
	}
	return fmt.Sprint(len(b)), nil
}

// save PATH TEXT writes a file: first a new file beside it, then a
// rename, so a crash leaves the old file or the new one.
func save(args []string) (string, error) {
	if len(args) != 2 {
		return "", fmt.Errorf(`wrong # args: should be "go::save path text"`)
	}
	tmp := args[0] + ".tmp"
	if err := os.WriteFile(tmp, []byte(args[1]), 0o644); err != nil {
		return "", err
	}
	if err := os.Rename(tmp, args[0]); err != nil {
		return "", err
	}
	msg := fmt.Sprintf("saved %d bytes to %s", len(args[1]), filepath.Base(args[0]))
	if _, err := ztcl.Eval("app::status Go " + word(msg)); err != nil {
		return "", err
	}
	return fmt.Sprint(len(args[1])), nil
}

// files DIR gives the Markdown files of a folder as a Tcl list.
func files(args []string) (string, error) {
	if len(args) != 1 {
		return "", fmt.Errorf(`wrong # args: should be "go::files dir"`)
	}
	ents, err := os.ReadDir(args[0])
	if err != nil {
		return "", err
	}
	var names []string
	for _, e := range ents {
		if !e.IsDir() && strings.HasSuffix(e.Name(), ".md") {
			names = append(names, word(e.Name()))
		}
	}
	sort.Strings(names)
	return strings.Join(names, " "), nil
}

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

// main is empty: the module is a reactor, and ztcl calls its commands.
func main() {}
