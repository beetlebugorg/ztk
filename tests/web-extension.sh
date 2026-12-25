#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the native commands of a package in the web build (ztk#2473):
# examples/web-extension builds ztk.wasm with its command demo::twice,
# and an app bundled into that module prints the output of the command.
# With -Dnone, the package builds the same file as `zig build wasm`.
# Use: tests/web-extension.sh      (after: zig build, zig build wasm)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
wasm="$root/zig-out/web/ztk.wasm"
[ -x "$ztk" ] && [ -f "$wasm" ] || { echo "SKIP: build first: zig build && zig build wasm"; exit 77; }
command -v node >/dev/null 2>&1 || { echo "SKIP: no node"; exit 77; }
work="$(mktemp -d)"
ext=
trap '[ -z "$ext" ] || kill $ext 2>/dev/null || :; rm -rf "$work" "$root/examples/web-extension/zig-pkg" "$root/examples/web-extension/.zig-cache"' EXIT
cd "$root/examples/web-extension"
# The cache is in the temp folder. Zig fetches the packages into
# zig-pkg/ of the example; the test removes it, so that nothing stays
# below examples/.
# The packages come first, so that the two builds never fill zig-pkg/ at once.
zig build --fetch --cache-dir "$work/cache"
# Both builds run at the same time: each one compiles on one core.
zig build --prefix "$work/ext" --cache-dir "$work/cache-ext" >"$work/ext.log" 2>&1 &
ext=$!
zig build -Dnone --prefix "$work/none" --cache-dir "$work/cache" || { wait $ext || true; exit 1; }
cmp "$wasm" "$work/none/web/ztk.wasm" || { echo "FAIL: the build with no extensions differs from zig build wasm"; exit 1; }
echo "ok: the build with no extensions is the same file as zig build wasm"
wait $ext || { cat "$work/ext.log"; echo "FAIL: the build with the extension"; exit 1; }
ext=
for f in ztk.js webgpu.js fonts/InterVariable.ttf; do
  [ -f "$work/ext/web/$f" ] || { echo "FAIL: no $f"; exit 1; }
done
mkdir -p "$work/app"
printf 'label .l -text [demo::twice 21]; pack .l\nputs "twice [demo::twice 21]"\n' >"$work/app/main.tcl"
(cd "$work/app" && "$ztk" bundle --target wasm --runner "$work/ext/web/ztk.wasm" -o "$work/app.wasm" main.tcl)
node "$root/tests/web-bundle.mjs" --app "$work/app.wasm" "twice 42"
