#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs tests/web-files.mjs on a page of the web build: the capability
# file, the save and the load of tk appdata and tk documents in
# IndexedDB, the file box of tk_getOpenFile and tk_getSaveFile with its
# device buttons, a download, and the picker of tk_chooseDirectory, in a
# headless Chromium.
# Use: tests/web-files.sh     (after: zig build wasm)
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
mkdir -p "$work/downloads"
printf 'picked line\n' > "$work/notes.txt"
mkdir -p "$work/folder/sub"
printf 'a\n' > "$work/folder/a.txt"
printf 'b\n' > "$work/folder/sub/b.txt"
port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
[ -x "$root/zig-out/bin/ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
"$root/zig-out/bin/ztk" --headless --allow socket,event "$root/tools/serve.tcl" "$port" "$root/zig-out/web" >/dev/null 2>&1 &
server=$!
trap 'kill $server 2>/dev/null; rm -rf "$work"' EXIT
for i in $(seq 50); do
    python3 -I -c "import socket; socket.create_connection(('127.0.0.1',$port),1)" 2>/dev/null && break
    sleep 0.1
done
timeout 150 node "$root/tests/web-files.mjs" "$browser" "$work/profile" "http://127.0.0.1:$port/index.html?example=none" "$work/notes.txt" "$work/downloads" \
    --enable-unsafe-swiftshader --use-angle=swiftshader
