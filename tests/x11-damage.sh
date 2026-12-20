#!/bin/sh
# Checks that the X window of ztk equals its last frame after many small
# changes, when each frame sends only its damage (src/platform/x11.zig).
# It runs on a private Xvfb, and needs ImageMagick (import, convert,
# compare).
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -e
ZTK=${1:-zig-out/bin/ztk}
case $ZTK in /*) ;; *) ZTK=$PWD/$ZTK ;; esac
for t in Xvfb import convert compare; do command -v $t >/dev/null || { echo "x11-damage: no $t"; exit 77; }; done
T=$(mktemp -d)
trap 'kill $ZP $XP 2>/dev/null; rm -rf $T' EXIT
D=:$((90 + $$ % 50))
Xvfb $D -screen 0 640x480x24 >/dev/null 2>&1 & XP=$!
sleep 1
DISPLAY=$D "$ZTK" --allow file,channels tests/x11-damage.tcl $T/snap.png > $T/out 2>&1 & ZP=$!
i=0; while ! grep -q ready $T/out 2>/dev/null; do i=$((i+1)); [ $i -gt 100 ] && { echo "x11-damage: no window"; exit 1; }; sleep 0.1; done
# No window manager: the window is at 0,0 of the root.
DISPLAY=$D import -window root -crop 300x200+0+0 +repage $T/win.png
# The snapshot draws the whole last scene; the window must equal it.
convert $T/snap.png -alpha off $T/snap24.png
n=$(compare -metric AE $T/win.png $T/snap24.png null: 2>&1 || true)
if [ "$n" != "0" ]; then echo "x11-damage: $n pixels differ from a whole draw"; exit 1; fi
echo "x11-damage: ok"
