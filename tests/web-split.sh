#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the web build in parts (ztk#845) against the one file, with
# tests/web-split.mjs in each headless browser on the PATH: Chromium and
# Firefox. FIREFOX or CHROMIUM gives the path of one. Then it checks that
# ztk bundle --target web takes the parts of an installed runtime `web`,
# and one file with none, and that --target wasm takes one file.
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
# The layout of a release: web/ next to the program, with one file. The
# runtime `web` has the module in parts too.
mkdir -p "$work/ztk/web" "$work/app"
cp "$ztk" "$work/ztk/ztk"
(cd "$root/zig-out/web" && cp -r ztk.wasm ztk.js webgpu.js fonts "$work/ztk/web/")
echo 'ztk::terminal .t; pack .t' >"$work/app/main.tcl"
cd "$work/app"
zip() { "$work/ztk/ztk" bundle --offline --target web ${2:-} -o "$work/$1/App.zip" main.tcl >"$work/log" 2>&1 && unzip -q "$work/$1/App.zip" -d "$work/$1"; }
export XDG_CACHE_HOME="$work/cache" HOME="$work"
if zip none && [ ! -e "$work/none/App/parts" ] && [ "$(wc -c <"$work/none/App/App.wasm")" -gt "$(wc -c <"$root/zig-out/web/ztk.wasm")" ]; then
    echo "ok: with no runtime, the zip of --target web has one file"
else
    echo "FAIL: --target web with no runtime"; cat "$work/log"; failed=1
fi
if zip bare --split || ! grep -q 'ztk runtime install web' "$work/log" || [ -e "$work/bare/App.zip" ]; then
    echo "FAIL: --split with no runtime"; cat "$work/log"; failed=1
else
    echo "ok: --split with no runtime names the command that installs it"
fi
runtime="$work/lib/ztk/runtime/web"
mkdir -p "$runtime"
cp -r "$work/ztk/web/." "$runtime/"
cp -r "$root/zig-out/web-split" "$runtime/split"
part="$(cd "$root/zig-out/web-split" && echo parts/terminal-*.wasm)"
check() { # NAME
    if zip "$1" --split && cmp "$root/zig-out/web-split/$part" "$work/$1/App/$part" && [ "$(wc -c <"$work/$1/App/App.wasm")" -lt "$(wc -c <"$root/zig-out/web/ztk.wasm")" ]; then
        echo "ok: with the runtime ($1) and --split, the zip has the module in parts"
    else
        echo "FAIL: --target web --split with the runtime ($1)"; cat "$work/log"; failed=1
    fi
}
check shipped
if zip plain && [ ! -e "$work/plain/App/parts" ]; then
    echo "ok: with the runtime and no --split, the zip has one file"
else
    echo "FAIL: --target web with the runtime and no --split"; cat "$work/log"; failed=1
fi
version="$(sed -n 's/.*\.version = "\(.*\)",/\1/p' "$root/build.zig.zon" | head -1)"
cached="$work/cache/ztk/runtime/$version/web"
mkdir -p "$(dirname "$cached")" && mv "$runtime" "$cached"
check cache
"$work/ztk/ztk" bundle --target wasm -o "$work/one/app.wasm" main.tcl >"$work/log" 2>&1 && [ ! -e "$work/one/parts" ] &&
    [ "$(wc -c <"$work/one/app.wasm")" -gt "$(wc -c <"$root/zig-out/web/ztk.wasm")" ] &&
    echo "ok: the module of --target wasm is one file" || { echo "FAIL: --target wasm"; cat "$work/log"; failed=1; }
if "$ztk" bundle --target wasm --runner "$root/zig-out/web-split/ztk.wasm" -o "$work/two.wasm" main.tcl >"$work/log" 2>&1 || ! grep -q 'this module is in parts' "$work/log"; then
    echo "FAIL: --target wasm with a runner in parts"; failed=1
else
    echo "ok: --target wasm takes no runner in parts"
fi
exit $failed
