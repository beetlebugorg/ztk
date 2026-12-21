#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs tests/web-damage.mjs on the playground of the web build with the
# WebGL 2 and the WebGPU renderers, in a headless Chromium: each frame
# with damage must equal a full draw of its scene (ztk#689).
# Use: tests/web-damage.sh     (after: zig build and zig build wasm)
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
port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
[ -x "$root/zig-out/bin/ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
"$root/zig-out/bin/ztk" --headless --allow socket,event "$root/tools/serve.tcl" "$port" "$root/zig-out/web" >/dev/null 2>&1 &
server=$!
# A browser can still write its profile as it ends, so the second rm waits.
trap 'kill $server 2>/dev/null; rm -rf "$work" 2>/dev/null || { sleep 1; rm -rf "$work"; }' EXIT
for i in $(seq 50); do
    python3 -I -c "import socket; socket.create_connection(('127.0.0.1',$port),1)" 2>/dev/null && break
    sleep 0.1
done
# The two runs have their own browser and profile, at the same time.
run() {
    renderer=$1; shift
    timeout 150 node "$root/tests/web-damage.mjs" "$browser" "$work/$renderer" "http://127.0.0.1:$port/index.html?example=counter&size=480x520&renderer=$renderer" "$@" \
        >"$work/$renderer.log" 2>&1
}
run webgl2 --enable-unsafe-swiftshader --use-angle=swiftshader &
first=$!
run webgpu --use-angle=vulkan --enable-features=Vulkan --use-vulkan=swiftshader --enable-unsafe-webgpu
second=$?
wait $first
first=$?
cat "$work/webgl2.log" "$work/webgpu.log"
[ $first -eq 0 ] && [ $second -eq 0 ]
