#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs ztk on a private Xvfb server and changes the Xft settings of the
# X resources while it runs (ztk#2170):
#   1. Xft.dpi 96: the text has gray edges (more than 2 colors).
#   2. Xft.hintstyle hintfull: the text changes, the size stays.
#   3. Xft.dpi 192 and Xft.antialias 0: the X window has twice the size,
#      the text has only black and white, and the logical size stays.
#   4. Xft.rgba rgb: the text has color fringes; before it, it has none.
# Use: tests/x11-fontrender.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
for tool in Xvfb xdotool xprop magick; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d /tmp/ztkx11.XXXX)"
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
resources() {
    xprop -root -f RESOURCE_MANAGER 8s -set RESOURCE_MANAGER "$(printf "$1")"
}
resources 'Xft.dpi:\t96\n'
stop="$tmp/stop"
env -u WAYLAND_DISPLAY XAUTHORITY="$tmp/none" timeout 30 "$ztk" "$root/tests/scripts/x11-fontrender.tcl" "$stop" >"$tmp/out" 2>"$tmp/err" &
zpid=$!
k=0
wid=""
while [ -z "$wid" ] && [ "$k" -lt 50 ]; do wid=$(xdotool search --name '^ztk fontrender$' 2>/dev/null | head -n 1); sleep 0.1; k=$((k + 1)); done
[ -n "$wid" ] || { echo "FAIL: no window"; cat "$tmp/err"; exit 1; }
sleep 1
geo() { xdotool getwindowgeometry "$wid" | sed -n 's/.*Geometry: //p'; }
colors() { magick "$1" -format %k info:; }
# The largest saturation of a pixel, 0 to 100.
saturation() { magick "$1" -colorspace HSL -channel G -separate +channel -format '%[fx:round(100*maxima)]' info:; }
magick import -window "$wid" "$tmp/a.png"
resources 'Xft.dpi:\t96\nXft.hintstyle:\thintfull\n'
sleep 1
magick import -window "$wid" "$tmp/b.png"
geo_b=$(geo)
resources 'Xft.dpi:\t192\nXft.antialias:\t0\n'
sleep 1
geo_c=$(geo)
magick import -window "$wid" "$tmp/c.png"
resources 'Xft.dpi:\t192\nXft.rgba:\trgb\n'
sleep 1
magick import -window "$wid" "$tmp/d.png"
touch "$stop"
wait "$zpid"
zpid=""
cat "$tmp/out"
ca=$(colors "$tmp/a.png")
cc=$(colors "$tmp/c.png")
diff_ab=$(magick compare -metric AE "$tmp/a.png" "$tmp/b.png" null: 2>&1 | cut -d' ' -f1)
sa=$(saturation "$tmp/a.png")
sd=$(saturation "$tmp/d.png")
echo "saturation: default $sa, Xft.rgba rgb $sd"
echo "colors: default $ca, no anti-aliasing $cc; changed pixels with hintfull: $diff_ab; X window $geo_b then $geo_c"
fail=0
[ "$ca" -gt 2 ] || { echo "FAIL: the default text has no gray edges"; fail=1; }
[ "$cc" -eq 2 ] || { echo "FAIL: the text with Xft.antialias 0 has $cc colors"; fail=1; }
[ "$diff_ab" != "0" ] || { echo "FAIL: hintfull did not change the text"; fail=1; }
[ "$sa" -eq 0 ] || { echo "FAIL: the default text has color"; fail=1; }
[ "$sd" -gt 10 ] || { echo "FAIL: the text with Xft.rgba rgb has no color fringes"; fail=1; }
[ "$geo_b" = "200x100" ] || { echo "FAIL: the X window is $geo_b at the dpi 96"; fail=1; }
[ "$geo_c" = "400x200" ] || { echo "FAIL: the X window is $geo_c at the dpi 192"; fail=1; }
grep -q '^size 200 100$' "$tmp/out" || { echo "FAIL: no line with: size 200 100"; fail=1; }
grep -v '^frames:\|slow frame' "$tmp/err" | grep . && { echo "FAIL: stderr above"; fail=1; }
[ "$fail" -eq 0 ] && echo "PASS: the live Xft settings"
exit "$fail"
