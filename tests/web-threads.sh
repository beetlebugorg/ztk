#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs tests/web-threads.mjs: the threads of an app with the grant
# "thread", each one a Web Worker (ztk#2262). In a headless Chromium.
# Use: tests/web-threads.sh     (after: zig build wasm)
# Exit status: 0 pass, 1 fail, 77 when a tool or the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
browser=""
for b in chromium chromium-browser google-chrome; do
    command -v "$b" >/dev/null 2>&1 && { browser="$b"; break; }
done
[ -n "$browser" ] || { echo "SKIP: no headless browser (chromium) on the path"; exit 77; }
[ -f "$root/zig-out/web/ztk.wasm" ] || { echo "SKIP: build the web files first: zig build wasm"; exit 77; }
command -v node >/dev/null 2>&1 || { echo "SKIP: node is not on the path"; exit 77; }
work="$(mktemp -d)"
mkdir "$work/site"
cp -R "$root/zig-out/web/." "$work/site/"
cp "$root/tests/web-threads.html" "$work/site/"
[ -x "$root/zig-out/bin/ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
# An app with `allow thread` in its manifest: a thread squares 6.
printf '%s\n' 'set t [thread::create {proc sq {x} {expr {$x * $x}}; thread::wait}]' 'thread::send -async $t {sq 6} ::r' > "$work/app.tcl"
"$root/zig-out/bin/ztk" bundle --target wasm --allow thread -o "$work/site/threads-app.wasm" "$work/app.tcl" >/dev/null || { echo "FAIL: ztk bundle --target wasm --allow thread"; exit 1; }
port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
[ -x "$root/zig-out/bin/ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
"$root/zig-out/bin/ztk" --headless --allow socket,event "$root/tools/serve.tcl" "$port" "$work/site" >/dev/null 2>&1 &
server=$!
trap 'kill $server 2>/dev/null; rm -rf "$work"' EXIT
for i in $(seq 50); do
    python3 -I -c "import socket; socket.create_connection(('127.0.0.1',$port),1)" 2>/dev/null && break
    sleep 0.1
done
timeout 150 node "$root/tests/web-threads.mjs" "$browser" "$work/profile" "http://127.0.0.1:$port/web-threads.html" \
    --enable-unsafe-swiftshader --use-angle=swiftshader
