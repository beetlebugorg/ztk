#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the web build of an unpacked release archive (ztk#2465). The
# program of the archive bundles the app of tests/webzip for the web with
# no --runner, so from web/ next to it. Each module that a script of the
# zip imports from "./NAME" must be in the zip. Node.js then loads ztk.js,
# ztcl.mjs, and ztcl-web.mjs of the zip, and runs the app of its module.
# Use: tests/release-web.sh DIR   (DIR: the folder of the archive, with ztk and web/)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
[ $# -eq 1 ] || { echo "use: tests/release-web.sh DIR" >&2; exit 2; }
dir="$(cd "$1" && pwd)"
command -v node >/dev/null 2>&1 || { echo "SKIP: no node"; exit 77; }
command -v unzip >/dev/null 2>&1 || { echo "SKIP: no unzip"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
(cd "$root/tests/webzip" && "$dir/ztk" bundle --target web --offline -o "$work/Hangar.zip" main.tcl lib app.css) >"$work/log" 2>&1 || {
    cat "$work/log" >&2
    exit 1
}
(cd "$work" && unzip -q Hangar.zip)
app="$work/Hangar"
for f in ztcl.mjs ztcl-web.mjs webidl-table.mjs; do
    [ -f "$app/$f" ] || { echo "release-web: the zip has no $f" >&2; exit 1; }
done
missing=0
for js in "$app"/*.js "$app"/*.mjs; do
    for f in $(grep -o "\(from \|import(new URL(\)[\"']\./[A-Za-z0-9_.-]*\.m\?js[\"']" "$js" | sed "s|.*[\"']\./||; s|[\"']\$||" | sort -u); do
        [ -f "$app/$f" ] || { echo "release-web: $(basename "$js") imports $f, which is not in the zip" >&2; missing=1; }
    done
done
[ "$missing" = 0 ]
node --input-type=module -e "
const d = process.argv[1];
for (const f of ['ztk.js', 'ztcl.mjs', 'ztcl-web.mjs']) await import(d + '/' + f);
console.log('release-web: the modules load');
" "$app"
node "$root/tests/web-bundle.mjs" --app "$app/Hangar.wasm" "web-zip: rows 3, note bay 4 closed|bay 5 open"
echo "release-web: ok"
