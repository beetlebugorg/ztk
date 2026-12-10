#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks ztk bundle --target web --serve (ztk#1025): the server of the
# folder of the zip on 127.0.0.1. It serves the page with the bridge of
# the console, the module as application/wasm, 404 for no file, and 405
# for another method, and it writes a line of the page's console to the
# terminal.
# Use: tests/web-serve.sh      (after: zig build, zig build wasm)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
wasm="$root/zig-out/web/ztk.wasm"
[ -x "$ztk" ] && [ -f "$wasm" ] || { echo "SKIP: build first: zig build && zig build wasm"; exit 77; }
command -v curl >/dev/null 2>&1 || { echo "SKIP: no curl"; exit 77; }
work="$(mktemp -d)"
pid=""
# The status of the server after the kill is no failure: under set -e,
# dash would exit with it in the trap.
trap '[ -z "$pid" ] || { kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null || :; }; rm -rf "$work"' EXIT
(cd "$root/tests/webzip" && exec "$ztk" bundle --target web --runner "$wasm" -o "$work/Hangar.zip" --serve --no-open --port 0 main.tcl lib app.css) >"$work/log" 2>&1 &
pid=$!
n=0
until grep -q '^serving at ' "$work/log"; do
    n=$((n + 1))
    [ "$n" -lt 120 ] && kill -0 "$pid" 2>/dev/null || { cat "$work/log" >&2; exit 1; }
    sleep 1
done
url="$(sed -n 's/^serving at \(http:[^ ]*\) .*/\1/p' "$work/log")"
fail() { printf 'web-serve: %s\n' "$1" >&2; cat "$work/log" >&2; exit 1; }
curl -sf "$url" >"$work/page" || fail "no page at $url"
grep -q 'navigator.sendBeacon' "$work/page" || fail "the page has no bridge"
grep -q '<title>Hangar</title>' "$work/page" || fail "the page is no page of the app"
got="$(curl -s -o /dev/null -w '%{http_code} %{content_type}' "${url}Hangar.wasm")"
[ "$got" = "200 application/wasm" ] || fail "Hangar.wasm: $got"
curl -sf "${url}fonts/InterVariable.ttf" | cmp -s - "$root/zig-out/web/fonts/InterVariable.ttf" || fail "fonts/InterVariable.ttf differs"
got="$(curl -s -o /dev/null -w '%{http_code}' "${url}nope.js")"
[ "$got" = 404 ] || fail "nope.js: $got"
got="$(curl -s -o /dev/null -w '%{http_code}' -X DELETE "$url")"
[ "$got" = 405 ] || fail "DELETE: $got"
got="$(curl -s -o /dev/null -w '%{http_code}' --data-binary 'warn web-serve: a line of the page' "${url}__ztk/log")"
[ "$got" = 204 ] || fail "the log: $got"
n=0
until grep -q '^page: warn: web-serve: a line of the page$' "$work/log"; do
    n=$((n + 1))
    [ "$n" -lt 10 ] || fail "no line of the page in the terminal"
    sleep 1
done
grep -q '^404 /nope.js$' "$work/log" || fail "no line of the 404"
[ -s "$work/Hangar.zip" ] || fail "no zip"
echo "web-serve: ok"
