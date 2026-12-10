#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the first build of a Go program of ztk as a user does it, in an
# empty folder (ztk#1854): go mod init, go get of the binding, the
# command cmd/ztk-sdk install, go build, and a run of a small window
# program with the headless backend. Before the install, go build must
# stop with the message of pkg-config that names ztk.
#
# The binding is the one of this checkout (a replace in go.mod), and the
# SDK is the one of a release: VERSION, or by default the newest tag v*
# of the repository. GOENV, GOCACHE, HOME, XDG_CACHE_HOME, and
# LOCALAPPDATA point into a temporary folder, so the run changes no setting of go and no cache of
# the user. It needs go, a C compiler for cgo (CC), pkg-config, and the
# network to GitHub. On Windows it runs in Git Bash.
# Use: tests/go-sdk.sh [VERSION]
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
version=${1:-$(git -C "$root" tag -l 'v*' --sort=-v:refname | head -1)}
version=${version#v}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
# go keeps its modules in GOPATH, below the real HOME by default.
GOPATH=$(go env GOPATH)
export GOPATH
# The cache of the SDK follows XDG_CACHE_HOME on Linux, HOME on macOS,
# and LOCALAPPDATA on Windows. A new GOCACHE builds the binding again, so
# the first go build runs pkg-config.
export GOENV="$dir/goenv" GOFLAGS=-mod=mod GOCACHE="$dir/gocache" XDG_CACHE_HOME="$dir/cache" HOME="$dir/home" LOCALAPPDATA="$dir/local"
mkdir -p "$HOME" "$LOCALAPPDATA"
mkdir "$dir/app"
cd "$dir/app"
go mod init example.com/app > /dev/null 2>&1
go mod edit -replace "github.com/beetlebugorg/ztk/bindings/go=$root/bindings/go"
cat > main.go <<'GO'
package main

import (
	"fmt"

	ztk "github.com/beetlebugorg/ztk/bindings/go"
)

func main() {
	if err := ztk.Init(ztk.Options{Headless: true}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	l, err := ztk.NewLabel(ztk.Root(), ztk.LabelOptions{Text: ztk.Ptr("hi")})
	if err != nil {
		panic(err)
	}
	l.Pack(ztk.Pack{})
	ztk.Update()
	ztk.Eval("label", ".probe", "-text", "probe")
	c, err := ztk.Eval("winfo", "class", ".probe")
	fmt.Printf("class = %s %v\n", c, err)
}
GO
go get github.com/beetlebugorg/ztk/bindings/go > /dev/null 2>&1
fail() { echo "FAIL: $*"; exit 1; }
if go build -o app . > build.log 2>&1; then
    fail "go build with no SDK linked"
fi
grep -q "Package ztk was not found" build.log || { cat build.log; fail "go build with no SDK does not name the package ztk"; }
echo "ok: go build with no SDK names the package ztk"
go run github.com/beetlebugorg/ztk/bindings/go/cmd/ztk-sdk install -version "$version" || fail "ztk-sdk install"
sdk=$(go run github.com/beetlebugorg/ztk/bindings/go/cmd/ztk-sdk path -version "$version") || fail "ztk-sdk path"
# Git Bash: the Windows path of the SDK in the form of the shell.
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) sdk=$(cygpath -u "$sdk") ;; esac
case "$sdk" in "$dir"/*) ;; *) fail "the SDK is outside the temporary folder: $sdk" ;; esac
[ -f "$sdk/ztk.pc" ] || fail "no ztk.pc in $sdk"
echo "ok: ztk-sdk install $version"
go build -o app . || fail "go build after the install"
echo "ok: go build"
# On Windows the DLLs are in bin/ of the SDK.
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) PATH="$sdk/bin:$PATH" ;; esac
out=$(./app)
[ "$out" = "class = Label <nil>" ] || fail "the run printed: $out"
echo "ok: the program runs: $out"
go run github.com/beetlebugorg/ztk/bindings/go/cmd/ztk-sdk install -version "$version" > again.log
grep -q "is in" again.log || fail "a second install downloads again"
echo "ok: a second install uses the cache"
echo "PASS: tests/go-sdk.sh with the SDK of ztk $version"
