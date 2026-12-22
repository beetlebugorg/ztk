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
# builds the extensions to WebAssembly, and runs the app of `ztk bundle`:
# a program file, and a macOS app folder with the runtime of x86_64-macos.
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
    (cd "$root/examples/polyglot" && timeout 600 "$ztk" test --build-extensions --allow file) >"$work/project.log" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ] && grep -q "Failed	0" "$work/project.log"; then
        echo "ok: ztk test of the project with its Rust and Go extensions"
    else
        echo "FAIL: ztk test of the project (exit $rc)"
        tail -20 "$work/project.log"
        fail=1
    fi
    # ztk bundle of the project: one program file, whose payload has the
    # modules and runs the loader before main.tcl. Go writes a file in
    # the folder of the program.
    mkdir -p "$work/bundle/run"
    if (cd "$root/examples/polyglot" && timeout 600 "$ztk" bundle -o "$work/bundle/polyglot") >"$work/bundle.log" 2>&1 &&
        (cd "$work/bundle/run" && ZTK_HEADLESS=1 timeout 60 ../polyglot --check) >"$work/bundle-got" 2>&1 &&
        cmp -s "$work/want" "$work/bundle-got"; then
        echo "ok: ztk bundle of the project: a program file with its extensions"
    else
        echo "FAIL: ztk bundle of the project"
        tail -10 "$work/bundle.log"
        diff "$work/want" "$work/bundle-got"
        fail=1
    fi
    # A macOS app folder has the modules in ext.zip, which the program
    # mounts read only. The program of Linux runs the folder, as the
    # start of an app folder reads only its path. It needs the runtime of
    # x86_64-macos (zig build runtimes -Druntime-targets=x86_64-macos).
    if [ ! -d "$root/zig-out/lib/ztk/runtime/x86_64-macos" ]; then
        echo "SKIP: the app folder: zig build runtimes -Druntime-targets=x86_64-macos"
    elif (cd "$root/examples/polyglot" && timeout 600 "$ztk" bundle -o "$work/bundle/Poly.app" --target x86_64-macos --no-sign) >"$work/app.log" 2>&1; then
        app="$work/bundle/Poly.app/Contents"
        cp "$ztk" "$app/MacOS/polyglot"
        (cd "$work/bundle/run" && rm -f note.md && ZTK_HEADLESS=1 timeout 60 "$app/MacOS/polyglot" --check) >"$work/app-got" 2>&1
        # With no capability, the modules still load from the mount, and
        # the mount takes no write.
        cat >"$app/Resources/app/nocap.tcl" <<'EOF2'
namespace eval app { proc stats args { return $args } }
puts [rust::stats "# a\n\nb"]
puts [catch {open //zipfs:/app/ext/x w} m]:$m
exit 0
EOF2
        sed -i.bak 's/^allow=.*/allow=/; s/^main=.*/main=nocap.tcl/' "$app/Resources/ztk.conf"
        ZTK_HEADLESS=1 timeout 60 "$app/MacOS/polyglot" >"$work/nocap-got" 2>&1
        printf '%s\n' '2 1 0 0 8057b0a88ac396e5' '1:couldn'"'"'t open "//zipfs:/app/ext/x": read-only file system' >"$work/nocap-want"
        if cmp -s "$work/want" "$work/app-got" && cmp -s "$work/nocap-want" "$work/nocap-got"; then
            echo "ok: ztk bundle of the project: an app folder with ext.zip, with and without the capability file"
        else
            echo "FAIL: the app folder"
            diff "$work/want" "$work/app-got"
            diff "$work/nocap-want" "$work/nocap-got"
            fail=1
        fi
    else
        echo "FAIL: ztk bundle of the app folder"
        tail -10 "$work/app.log"
        fail=1
    fi
    # A web bundle has the modules in the payload of its module, and its
    # check runs the payload with no capability: the loader runs there
    # too. An APK has them in assets/ext.zip, with ext=1 in ztk.conf; the
    # start of the app runs only on Android, so the test reads the APK.
    # The example reads ::env for its tests, which the scan finds; the
    # run of the app must find nothing.
    (cd "$root/examples/polyglot" && timeout 600 "$ztk" bundle --target web --check) >"$work/web.log" 2>&1
    if grep -q 'findings* in' "$work/web.log" && ! grep -q 'the run of the app' "$work/web.log" && ! grep -v '::env' "$work/web.log" | grep -q '^main.tcl:\|^ext/'; then
        echo "ok: ztk bundle --target web --check of the project: the loader runs with no capability"
    else
        echo "FAIL: ztk bundle --target web --check of the project"
        tail -10 "$work/web.log"
        fail=1
    fi
    # A runner with no code: the APK is only read here.
    echo 'export fn ztk_fake() void {}' >"$work/bundle/fake.zig"
    zig build-lib -dynamic -target aarch64-linux-none -O ReleaseSmall "$work/bundle/fake.zig" -femit-bin="$work/bundle/libfake.so" >"$work/apk.log" 2>&1
    rm -rf "$work/apk" && mkdir -p "$work/apk"
    if (cd "$root/examples/polyglot" && timeout 600 "$ztk" bundle -o "$work/bundle/Poly.apk" --target aarch64-linux-android --runner "$work/bundle/libfake.so") >"$work/apk.log" 2>&1 &&
        (cd "$work/apk" && unzip -q ../bundle/Poly.apk assets/ztk.conf assets/ext.zip && unzip -l assets/ext.zip) >"$work/apk-list" 2>&1 &&
        grep -qx 'ext=1' "$work/apk/assets/ztk.conf" && grep -q 'ext/load.tcl' "$work/apk-list" && grep -q '\.wasm' "$work/apk-list"; then
        echo "ok: ztk bundle of the project as an APK: assets/ext.zip and ext=1"
    else
        echo "FAIL: ztk bundle of the project as an APK"
        tail -n 10 "$work/apk.log" "$work/apk-list"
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
