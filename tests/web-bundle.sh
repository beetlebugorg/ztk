#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks one ztk.wasm with the app inside: `ztk bundle --target wasm`
# writes two apps, and tests/web-bundle.mjs runs them in Node.js with the
# CPU renderer. The first one draws the same frame as the same script in
# the plain ztk.wasm; the second one sources a file of its bundle and
# loads a style sheet of it; the third one has the loader ext/load.tcl of
# the extensions of a project, which the mount runs before main.tcl
# (ztk#2351).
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
# An app with the loader of its extensions (ztk#2351): the payload has
# ext/load.tcl, and the mount runs it before main.tcl, so a variable the
# loader sets is there when the app reads it. The check runs in the
# plain ztk.wasm in Node.js, so it needs no browser and no cargo.
mkdir -p "$work/ext/ext"
printf 'set ::loaded "the loader ran"\n' >"$work/ext/ext/load.tcl"
cat >"$work/ext/main.tcl" <<'TCL'
label .l -text $::loaded
pack .l
puts "main sees $::loaded"
TCL
(cd "$work/ext" && "$ztk" bundle --target wasm --runner "$wasm" -o "$work/ext.wasm" main.tcl ext/load.tcl)
node "$root/tests/web-bundle.mjs" --app "$work/ext.wasm" "main sees the loader ran"
# A name with each character that Tcl substitutes is one word.
odd='a {b $c [d] ;e.tcl'
cp "$work/ext/main.tcl" "$work/ext/$odd"
(cd "$work/ext" && "$ztk" bundle --target wasm --runner "$wasm" -o "$work/odd.wasm" "$odd" ext/load.tcl)
node "$root/tests/web-bundle.mjs" --app "$work/odd.wasm" "main sees the loader ran"
# An error of a first script has its file and its line.
printf '# one\n\nerror "the loader broke"\n' >"$work/ext/ext/load.tcl"
(cd "$work/ext" && "$ztk" bundle --target wasm --runner "$wasm" -o "$work/bad.wasm" main.tcl ext/load.tcl)
node "$root/tests/web-bundle.mjs" --mount-error "$work/bad.wasm" "the loader broke" "ext/load.tcl" "line 3"
# A module that has an app already is no base.
if "$ztk" bundle --target wasm --runner "$work/one.wasm" -o "$work/two.wasm" "$work/one.tcl" 2>"$work/err"; then
    echo "FAIL: a bundle as the base"; exit 1
fi
grep -q "a bundle already" "$work/err" && echo "ok: a bundle is no base"
