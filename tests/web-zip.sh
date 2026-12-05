#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Checks the zip of ztk bundle --target web (ztk#1025). The app of
# tests/webzip gives a zip with the folder Hangar/: the module, the page,
# the start, ztk.js, webgpu.js, the fonts, the icon, and the README. The
# module of the zip runs the app in Node.js (tests/web-bundle.mjs). The
# app of tests/webcheck has findings, so it gives no zip, and one with
# --force. With no --runner, the ztk of the source tree makes its web
# build.
# Use: tests/web-zip.sh      (after: zig build, zig build wasm)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
wasm="$root/zig-out/web/ztk.wasm"
[ -x "$ztk" ] && [ -f "$wasm" ] || { echo "SKIP: build first: zig build && zig build wasm"; exit 77; }
command -v node >/dev/null 2>&1 || { echo "SKIP: no node"; exit 77; }
command -v unzip >/dev/null 2>&1 || { echo "SKIP: no unzip"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
(cd "$root/tests/webzip" && "$ztk" bundle --target web --runner "$wasm" --icon "$root/tests/golden/box-plain.png" -o "$work/out/Hangar.zip" main.tcl lib app.css) >"$work/log" 2>&1 || {
    cat "$work/log" >&2
    exit 1
}
grep -q '^no findings: wrote ' "$work/log" || { cat "$work/log" >&2; exit 1; }
(cd "$work/out" && unzip -q Hangar.zip)
got="$(cd "$work/out" && find Hangar -type f | LC_ALL=C sort | tr '\n' ' ')"
want="Hangar/Hangar.wasm Hangar/README.txt Hangar/fonts/InterVariable.ttf Hangar/fonts/JetBrainsMono-Regular.ttf Hangar/fonts/LICENSE-Inter.txt Hangar/fonts/LICENSE-JetBrainsMono.txt Hangar/icon.png Hangar/index.html Hangar/main.js Hangar/webgpu.js Hangar/ztk.js "
[ "$got" = "$want" ] || { printf 'web-zip: the files:\n%s\nwant:\n%s\n' "$got" "$want" >&2; exit 1; }
grep -q '<title>Hangar</title>' "$work/out/Hangar/index.html"
grep -q 'wasm: "Hangar.wasm",' "$work/out/Hangar/main.js"
cmp -s "$root/zig-out/web/ztk.js" "$work/out/Hangar/ztk.js"
node "$root/tests/web-bundle.mjs" --app "$work/out/Hangar/Hangar.wasm" "web-zip: rows 3, note bay 4 closed|bay 5 open"
# Findings: no zip, and exit code 1. With --force: the zip.
if (cd "$root/tests/webcheck" && "$ztk" bundle --target web --runner "$wasm" -o "$work/bad/Bad.zip" main.tcl lib) >"$work/log" 2>&1; then
    echo "web-zip: the app with findings gave exit code 0" >&2
    exit 1
fi
[ ! -e "$work/bad/Bad.zip" ] || { echo "web-zip: a zip with findings" >&2; exit 1; }
grep -q 'no zip written' "$work/log"
(cd "$root/tests/webcheck" && "$ztk" bundle --target web --force --runner "$wasm" -o "$work/bad/Bad.zip" main.tcl lib) >"$work/log" 2>&1
grep -q "2 findings in 2 files; wrote $work/bad/Bad.zip" "$work/log" && [ -s "$work/bad/Bad.zip" ]
# With no --runner, a ztk of the source tree makes its web build when the
# stamp of the program is not there (ztk#1370).
rm -f "$root/zig-out/web/ztk-program.txt"
(cd "$root/tests/webzip" && "$ztk" bundle --target web -o "$work/src/Hangar.zip" main.tcl lib app.css) >"$work/log" 2>&1 || {
    cat "$work/log" >&2
    exit 1
}
grep -q '^ztk bundle: building the web build of ztk (zig build wasm), one time only$' "$work/log"
[ -s "$work/src/Hangar.zip" ] && [ -f "$root/zig-out/web/ztk-program.txt" ]
echo "web-zip: ok"
