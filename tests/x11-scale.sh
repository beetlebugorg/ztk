#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs ztk on a private Xvfb server with `Xft.dpi: 192` in the X
# resources, and checks the scale 2: the X window has twice the logical
# size, and a click reaches the script in logical pixels.
# Use: tests/x11-scale.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
for tool in Xvfb xdotool xprop; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d /tmp/ztkx11.XXXX)"
# A free display number.
n=90
while [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ]; do n=$((n + 1)); done
Xvfb ":$n" -screen 0 800x600x24 -nolisten tcp -noreset >"$tmp/xvfb.log" 2>&1 &
xpid=$!
zpid=""
cleanup() {
    [ -n "$zpid" ] && kill "$zpid" 2>/dev/null
    kill "$xpid" 2>/dev/null
    wait "$xpid" 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT
k=0
while [ ! -S "/tmp/.X11-unix/X$n" ] && [ "$k" -lt 50 ]; do sleep 0.1; k=$((k + 1)); done
[ -S "/tmp/.X11-unix/X$n" ] || { echo "FAIL: Xvfb has no socket"; exit 1; }
export DISPLAY=":$n"
# The server keeps the property with -noreset after xprop ends.
xprop -root -f RESOURCE_MANAGER 8s -set RESOURCE_MANAGER "$(printf 'Xft.antialias:\t1\nXft.dpi:\t192\n')"
stop="$tmp/stop"
env -u WAYLAND_DISPLAY XAUTHORITY="$tmp/none" timeout 30 "$ztk" "$root/tests/scripts/x11-scale.tcl" "$stop" >"$tmp/out" 2>"$tmp/err" &
zpid=$!
k=0
wid=""
while [ -z "$wid" ] && [ "$k" -lt 50 ]; do wid=$(xdotool search --name '^ztk scale$' 2>/dev/null | head -n 1); sleep 0.1; k=$((k + 1)); done
[ -n "$wid" ] || { echo "FAIL: no window"; cat "$tmp/err"; exit 1; }
sleep 1
geo=$(xdotool getwindowgeometry "$wid" | sed -n 's/.*Geometry: //p')
xdotool mousemove --window "$wid" 100 60 click 1
sleep 0.5
touch "$stop"
wait "$zpid"
zpid=""
cat "$tmp/out"
echo "X window $geo"
fail=0
[ "$geo" = "400x200" ] || { echo "FAIL: the X window is $geo"; fail=1; }
grep -q '^click 50 30$' "$tmp/out" || { echo "FAIL: no line with: click 50 30"; fail=1; }
grep -q '^size 200 100$' "$tmp/out" || { echo "FAIL: no line with: size 200 100"; fail=1; }
grep -v '^frames:\|slow frame' "$tmp/err" | grep . && { echo "FAIL: stderr above"; fail=1; }
[ "$fail" -eq 0 ] && echo "PASS: the scale 2 of Xft.dpi"
exit "$fail"
