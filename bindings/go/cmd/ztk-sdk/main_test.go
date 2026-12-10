// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// The key of this program is the key of the ztk program.
func TestPublicKey(t *testing.T) {
	b, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "src", "bundle", "runtime-key.txt"))
	if err != nil {
		t.Skip("not in the ztk repository:", err)
	}
	if got := strings.TrimSpace(string(b)); got != publicKey {
		t.Fatalf("the key is %s, and src/bundle/runtime-key.txt has %s", publicKey, got)
	}
}

func TestReadPC(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "a b")
	os.MkdirAll(dir, 0o755)
	pc := filepath.Join(dir, "ztk.pc")
	os.WriteFile(pc, []byte("prefix=${pcfiledir}\nlibdir=${prefix}/lib\n\nName: ztk\nVersion: 1.0.0\nLibs: -L${libdir} -ltk8.6\nCflags: -I${prefix}/include\n"), 0o644)
	f, err := readPC(pc)
	if err != nil {
		t.Fatal(err)
	}
	d := strings.ReplaceAll(filepath.ToSlash(dir), " ", `\ `)
	if f["Libs"] != "-L"+d+"/lib -ltk8.6" || f["Cflags"] != "-I"+d+"/include" || f["Version"] != "1.0.0" {
		t.Fatalf("got %q", f)
	}
}
