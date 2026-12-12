// The polyglot example as a Go program that embeds ztk: the Go main
// program makes the app of ztk, adds the Go commands go::open, go::save, and go::files,
// gives the interpreter to the Rust library (rust/), which adds
// rust::stats, and runs ../main.tcl, the window: the same script as the
// project of the folder above, with the same command names. The script calls Go and
// Rust, and each of them calls back into Tcl with Eval: go::open gives
// the text to app::loaded, and rust::stats gives its counts to
// app::stats.
//
// Build: cargo build --release in rust/, then go build here (README.md).
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

/*
#cgo LDFLAGS: -L${SRCDIR}/rust/target/release -lpolyglot_rust
#cgo linux LDFLAGS: -lm -ldl -lpthread
#cgo darwin LDFLAGS: -framework CoreFoundation -framework Security
#cgo windows LDFLAGS: -lws2_32 -luserenv -lntdll -lbcrypt
void polyglot_rust_register(void *interp);
*/
import "C"

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

// script reads the window: POLYGLOT_SCRIPT, else main.tcl next to the
// program or in the folder above it, else ../main.tcl of the current folder.
func script() (string, error) {
	var tries []string
	if p := os.Getenv("POLYGLOT_SCRIPT"); p != "" {
		tries = append(tries, p)
	}
	if exe, err := os.Executable(); err == nil {
		d := filepath.Dir(exe)
		tries = append(tries, filepath.Join(d, "main.tcl"), filepath.Join(d, "..", "main.tcl"))
	}
	tries = append(tries, filepath.Join("..", "main.tcl"))
	for _, p := range tries {
		if b, err := os.ReadFile(p); err == nil {
			return string(b), nil
		}
	}
	return "", fmt.Errorf("no main.tcl: set POLYGLOT_SCRIPT")
}

func main() {
	app, err := ztk.New(ztk.Options{})
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	defer app.Close()

	// go::open PATH reads a file and gives its text to the script.
	app.Command("go::open", func(args []string) (string, error) {
		if len(args) != 1 {
			return "", fmt.Errorf(`wrong # args: should be "go::open path"`)
		}
		b, err := os.ReadFile(args[0])
		if err != nil {
			return "", err
		}
		// The call back into Tcl.
		if _, err := app.Eval("app::loaded", args[0], string(b)); err != nil {
			return "", err
		}
		return fmt.Sprint(len(b)), nil
	})
	// go::save PATH TEXT writes a file: first a new file beside it, then a
	// rename, so a crash leaves the old file or the new one.
	app.Command("go::save", func(args []string) (string, error) {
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
		if _, err := app.Eval("app::status", "Go", msg); err != nil {
			return "", err
		}
		return fmt.Sprint(len(args[1])), nil
	})
	// go::files DIR gives the Markdown files of a folder as a Tcl list.
	app.Command("go::files", func(args []string) (string, error) {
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
				names = append(names, e.Name())
			}
		}
		sort.Strings(names)
		// Tcl makes the list, so each name is one word.
		return app.Eval(append([]string{"list"}, names...)...)
	})

	// Rust adds its commands to the same interpreter.
	C.polyglot_rust_register(app.Interp())

	argv, err := app.Eval(append([]string{"list"}, os.Args[1:]...)...)
	if err == nil {
		_, err = app.Eval("set", "::argv", argv)
	}
	var text string
	if err == nil {
		text, err = script()
	}
	if err == nil {
		_, err = app.Eval("eval", text)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "main.tcl:", err)
		os.Exit(1)
	}
	app.Run()
}
