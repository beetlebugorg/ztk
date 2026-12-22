#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the web build in parts (ztk#845) against the one file, with
# tests/web-split.mjs in each headless browser on the PATH: Chromium and
# Firefox. FIREFOX or CHROMIUM gives the path of one. Then it checks that
# ztk bundle --target web takes the parts, and that --target wasm takes
# the module in one file.
# Use: tests/web-split.sh      (after: zig build && zig build wasm wasm-split)
# Exit status: 0 pass, 1 fail, 77 when a tool or the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
[ -f "$root/zig-out/web/ztk.wasm" ] && [ -f "$root/zig-out/web-split/ztk.wasm" ] && [ -x "$ztk" ] || { echo "SKIP: build first: zig build && zig build wasm wasm-split"; exit 77; }
for t in node unzip; do command -v $t >/dev/null 2>&1 || { echo "SKIP: no $t"; exit 77; }; done
work="$(mktemp -d)"
trap 'rm -rf "$work" 2>/dev/null || { sleep 1; rm -rf "$work"; }' EXIT
chromium="${CHROMIUM:-}"
for b in chromium chromium-browser google-chrome; do
    [ -n "$chromium" ] || chromium="$(command -v $b || true)"
done
firefox="${FIREFOX:-$(command -v firefox || true)}"
[ -n "$chromium$firefox" ] || { echo "SKIP: no headless browser on the path"; exit 77; }
failed=0
for b in "$chromium" "$firefox"; do
    [ -n "$b" ] || { echo "SKIP: only one of Chromium and Firefox is on the path"; continue; }
    HOME="$work" node "$root/tests/web-split.mjs" "$b" "$work/profile-$(basename "$b")" || failed=1
done
# The layout of a release: web/ next to the program, with web/split/.
mkdir -p "$work/ztk/web" "$work/app"
cp "$ztk" "$work/ztk/ztk"
(cd "$root/zig-out/web" && cp -r ztk.wasm ztk.js webgpu.js fonts "$work/ztk/web/")
cp -r "$root/zig-out/web-split" "$work/ztk/web/split"
echo 'ztk::terminal .t; pack .t' >"$work/app/main.tcl"
cd "$work/app"
part="$(cd "$root/zig-out/web-split" && echo parts/terminal-*.wasm)"
"$work/ztk/ztk" bundle --target web -o "$work/App.zip" main.tcl >"$work/log" 2>&1 && unzip -q "$work/App.zip" -d "$work" &&
    cmp "$root/zig-out/web-split/$part" "$work/App/$part" && [ "$(wc -c <"$work/App/App.wasm")" -lt "$(wc -c <"$root/zig-out/web/ztk.wasm")" ] &&
    echo "ok: the zip of --target web has the module in parts" || { echo "FAIL: --target web"; cat "$work/log"; failed=1; }
"$work/ztk/ztk" bundle --target wasm -o "$work/one/app.wasm" main.tcl >"$work/log" 2>&1 && [ ! -e "$work/one/parts" ] &&
    [ "$(wc -c <"$work/one/app.wasm")" -gt "$(wc -c <"$root/zig-out/web/ztk.wasm")" ] &&
    echo "ok: the module of --target wasm is one file" || { echo "FAIL: --target wasm"; cat "$work/log"; failed=1; }
if "$ztk" bundle --target wasm --runner "$root/zig-out/web-split/ztk.wasm" -o "$work/two.wasm" main.tcl >"$work/log" 2>&1 || ! grep -q 'this module is in parts' "$work/log"; then
    echo "FAIL: --target wasm with a runner in parts"; failed=1
else
    echo "ok: --target wasm takes no runner in parts"
fi
exit $failed
