#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks one ztk.wasm with the app inside: `ztk bundle --target wasm`
# writes two apps, and tests/web-bundle.mjs runs them in Node.js with the
# CPU renderer. The first one draws the same frame as the same script in
# the plain ztk.wasm; the second one sources a file of its bundle and
# loads a style sheet of it.
# Use: tests/web-bundle.sh      (after: zig build, zig build wasm)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
wasm="$root/zig-out/web/ztk.wasm"
[ -x "$ztk" ] && [ -f "$wasm" ] || { echo "SKIP: build first: zig build && zig build wasm"; exit 77; }
command -v node >/dev/null 2>&1 || { echo "SKIP: no node"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
printf 'label .l -text "From the bundle"; pack .l\nputs "bundle ran"\n' >"$work/one.tcl"
"$ztk" bundle --target wasm --runner "$wasm" -o "$work/one.wasm" "$work/one.tcl"
node "$root/tests/web-bundle.mjs" "$wasm" "$work/one.wasm" "$work/one.tcl"
mkdir -p "$work/app/lib"
cat >"$work/app/main.tcl" <<'TCL'
source [file join [file dirname [info script]] lib/data.tcl]
ztk::style load app.css
label .title -text "Hangar $::hangar"
ztk::class .title add big
pack .title
foreach row $::rows { label .r[incr n] -text $row; pack .r$n -anchor w }
puts "rows [llength $::rows] script [info script]"
TCL
printf 'set ::hangar 7\nset ::rows {{bay 1 ready} {bay 2 fueling} {bay 3 empty}}\n' >"$work/app/lib/data.tcl"
printf 'Label.big { font-size: 20px; font-weight: bold; }\n' >"$work/app/app.css"
(cd "$work/app" && "$ztk" bundle --target wasm --runner "$wasm" -o "$work/app.wasm" main.tcl lib/data.tcl app.css)
node "$root/tests/web-bundle.mjs" --app "$work/app.wasm" "rows 3 script //zipfs:/app/main.tcl"
# An app with the capability file writes the folder of tk appdata, in memory.
mkdir -p "$work/files"
printf 'set f [open [tk appdata]/x.txt w]; puts $f hi; close $f\nputs "appdata [tk appdata] files [glob -tails -directory [tk appdata] *]"\n' >"$work/files/main.tcl"
(cd "$work/files" && "$ztk" bundle --target wasm --allow file,channels --runner "$wasm" -o "$work/files.wasm" main.tcl)
node "$root/tests/web-bundle.mjs" --app "$work/files.wasm" "appdata /appdata files x.txt"
# A project with an extension (ztk#2351): the loader runs at the mount,
# in the module, with no capability. It needs cargo and wasm32-wasip1.
if command -v cargo >/dev/null 2>&1; then
    mkdir -p "$work/ext"
    cp -R "$root/examples/polyglot/rust" "$work/ext/rust"
    printf 'format 1\nkind app\nname ext\nversion 0.1.0\ntcl 8.6\nmain main.tcl\nextensions {{path rust}}\nallow {}\n' >"$work/ext/ztcl.project"
    printf 'namespace eval app { proc stats args { return $args } }\nputs [rust::stats "# a\\n\\nb"]\n' >"$work/ext/main.tcl"
    (cd "$work/ext" && "$ztk" bundle --target wasm --runner "$wasm" -o "$work/ext.wasm")
    node "$root/tests/web-bundle.mjs" --app "$work/ext.wasm" "2 1 0 0 8057b0a88ac396e5"
else
    echo "SKIP: the project with an extension: no cargo"
fi
# A module that has an app already is no base.
if "$ztk" bundle --target wasm --runner "$work/one.wasm" -o "$work/two.wasm" "$work/one.tcl" 2>"$work/err"; then
    echo "FAIL: a bundle as the base"; exit 1
fi
grep -q "a bundle already" "$work/err" && echo "ok: a bundle is no base"
