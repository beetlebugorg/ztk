#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds the embed form of the polyglot example (examples/polyglot/embed):
# the Rust library with cargo, then the Go program with go build, both on
# the libztk of zig-out/lib. Runs the tests of the Rust library, and then the program
# with ZTK_HEADLESS=1 and POLYGLOT_CHECK: the script saves and opens a
# file through Go, Rust counts the text, and the script prints what each
# language put in the window. The lines must equal the expected lines.
# With the argument `shots`, it writes docs/site/shots/polyglot-light.png
# and polyglot-dark.png at the scale 2, with ZTK_SCALE=2.
# Then it runs `ztk test` in the project form (examples/polyglot), which
# builds the extensions to WebAssembly.
# Use: tests/polyglot.sh [shots]     (after: zig build, zig build bindings, zig build libztk)
# Exit status: 0 pass, 1 fail, 77 when a tool or the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
for t in go cargo pkg-config; do
    command -v "$t" >/dev/null 2>&1 || { echo "SKIP: $t is not on the path"; exit 77; }
done
lib="$root/zig-out/lib"
[ -f "$lib/pkgconfig/ztk.pc" ] || { echo "SKIP: build libztk first: zig build libztk"; exit 77; }
[ -f "$root/bindings/go/abi_gen.go" ] || { echo "SKIP: write the bindings first: zig build bindings"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ex="$root/examples/polyglot/embed"
export POLYGLOT_SCRIPT="$root/examples/polyglot/main.tcl" ZTK_LIB_DIR="$lib" CARGO_TARGET_DIR="$ex/rust/target" PKG_CONFIG_PATH="$lib/pkgconfig"
fail=0
(cd "$ex/rust" && cargo test --release -q >"$work/cargo-test.log" 2>&1) || { echo "FAIL: cargo test"; tail -20 "$work/cargo-test.log"; exit 1; }
echo "ok: the tests of the Rust library"
(cd "$ex/rust" && cargo build --release -q >"$work/cargo.log" 2>&1) || { echo "FAIL: cargo build"; tail -20 "$work/cargo.log"; exit 1; }
(cd "$ex" && go build -o "$work/polyglot" . >"$work/go.log" 2>&1) || { echo "FAIL: go build"; tail -20 "$work/go.log"; exit 1; }
echo "ok: go build links the Rust library and libztk"

# run DIR SCHEME [SHOT]: the program in the check mode.
run() {
    mkdir -p "$1"
    cd "$1" || return 1
    if [ -n "${3:-}" ]; then
        ZTK_HEADLESS=1 ZTK_SCALE=2 ZTK_NO_ANIMATION=1 POLYGLOT_CHECK="$1" POLYGLOT_SCHEME="$2" POLYGLOT_SHOT="$3" timeout 60 "$work/polyglot"
    else
        ZTK_HEADLESS=1 ZTK_NO_ANIMATION=1 POLYGLOT_CHECK="$1" POLYGLOT_SCHEME="$2" timeout 60 "$work/polyglot"
    fi
    rc=$?
    cd "$root"
    return "$rc"
}
cat >"$work/want" <<'WANT'
save: Go: saved 64 bytes to note.md
open: Go: read 64 characters from note.md
go files: note.md
tcl text: 64 characters
stats: Rust: 6 words, 2 headings, 1 link, 2 lines of code, FNV-1a 14509d5d64a8e2df
WANT
run "$work/check" light >"$work/got" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && cmp -s "$work/want" "$work/got"; then
    echo "ok: Tcl calls Go and Rust, and both call back into Tcl"
else
    echo "FAIL: the output of the check (exit $rc)"
    diff "$work/want" "$work/got"
    fail=1
fi
# The project form: `ztk test` builds the Rust and the Go extension to
# WebAssembly (ztcl#2379) and runs examples/polyglot/tests with them. It
# needs the target wasm32-wasip1 of Rust.
ztk="$root/zig-out/bin/ztk"
if [ ! -x "$ztk" ]; then
    echo "SKIP: the project form: build ztk first: zig build"
elif ! rustup target list --installed 2>/dev/null | grep -qx wasm32-wasip1; then
    echo "SKIP: the project form: rustup target add wasm32-wasip1"
elif ! go env GOVERSION | grep -Eq '^go1\.(2[4-9]|[3-9][0-9])'; then
    echo "SKIP: the project form: a Go extension needs Go 1.24 or later"
else
    (cd "$root/examples/polyglot" && timeout 600 "$ztk" test) >"$work/project.log" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ] && grep -q "Failed	0" "$work/project.log"; then
        echo "ok: ztk test of the project with its Rust and Go extensions"
    else
        echo "FAIL: ztk test of the project (exit $rc)"
        tail -20 "$work/project.log"
        fail=1
    fi
fi
if [ "${1:-}" = shots ]; then
    for s in light dark; do
        rm -rf "$work/shot-$s"
        run "$work/shot-$s" "$s" "$root/docs/site/shots/polyglot-$s.png" >"$work/shot-$s.log" 2>&1 || { echo "FAIL: the picture $s"; fail=1; }
        grep -qx "picture: scale 2" "$work/shot-$s.log" || { echo "FAIL: the picture $s is not at the scale 2"; tail -3 "$work/shot-$s.log"; fail=1; }
    done
    [ "$fail" -eq 0 ] && echo "ok: docs/site/shots/polyglot-light.png and polyglot-dark.png, at the scale 2 (ZTK_SCALE)"
fi
exit "$fail"
