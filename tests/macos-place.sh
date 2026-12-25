#!/bin/sh
# Tests the screen, the place, and the zoom of a window on macOS
# (src/platform/macos/appkit.zig): it runs tests/macos/place.tcl with a
# true window. AppKit gives the size of the screen to compare with. It
# needs a session with a screen, so it runs by hand, as
# tests/macos-a11y.sh does.
# Usage: tests/macos-place.sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
zig build ${ZTK_FORK:+--fork="$ZTK_FORK"}
out=$(zig-out/bin/ztk tests/macos/place.tcl)
echo "$out"
fail() { echo "macos-place.sh: $1" >&2; exit 1; }
screen=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); const s = $.NSScreen.screens.objectAtIndex(0).frame.size; s.width + "x" + s.height')
echo "$out" | grep -qx "screen $screen" || fail "the screen has $screen points"
echo "$out" | grep -qx "placed 300x200+400+150 normal 0" || fail "wm geometry did not place the window"
echo "$out" | grep -qx "moved 300x200+60+240 normal 0" || fail "wm geometry did not move the window"
echo "$out" | grep -qx "grown 360x250+60+240 normal 0" || fail "the window did not keep its top left corner"
echo "$out" | grep -q "^zoomed .* zoomed 1$" || fail "wm state zoomed did nothing"
echo "$out" | grep -qx "normal 360x250+60+240 normal 0" || fail "the window did not go back to its place"
echo "$out" | grep -qx "fixed 360x250+60+240 normal 0" || fail "a window of a fixed size was zoomed"
echo "macos-place.sh: passed"
