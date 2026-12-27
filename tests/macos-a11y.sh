#!/bin/sh
# Tests the elements that VoiceOver gets for the Tk widgets of a macOS
# window (src/platform/macos/access.zig): it starts tests/macos/a11y.tcl,
# reads the tree of its window through the accessibility API of macOS
# with tools/macos/axdump.swift, the API that VoiceOver reads, and
# presses the button Water. It needs the permission of Accessibility for
# the terminal (System Settings, Privacy and Security), so it runs by
# hand: the macOS runners of CI have no such permission.
# Usage: tests/macos-a11y.sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
zig build ${ZTK_FORK:+--fork="$ZTK_FORK"}
mkdir -p zig-out/macos
swiftc -O tools/macos/axdump.swift -o zig-out/macos/axdump
log=zig-out/macos/a11y.txt
zig-out/bin/ztk tests/macos/a11y.tcl >"$log" 2>&1 &
pid=$!
sleep 3
out=$(zig-out/macos/axdump "$pid" Water)
sleep 1
kill "$pid" 2>/dev/null || true
echo "$out"
fail() { echo "macos-a11y.sh: $1" >&2; exit 1; }
echo "$out" | grep -q '^ax: not trusted' && fail "the terminal has no permission of Accessibility"
# depth|role|label|value|enabled|frame
echo "$out" | grep -q '^ax: 1|AXStaticText|Plants||1|' || fail "no static text Plants"
echo "$out" | grep -q '^ax: 1|AXButton|Water||1|' || fail "no button Water"
echo "$out" | grep -q '^ax: 1|AXCheckBox|Daily|1|1|' || fail "no check box Daily with the value 1"
echo "$out" | grep -q '^ax: 1|AXTextField|Plants|Fern|1|' || fail "no text field Plants with the value Fern"
echo "$out" | grep -q '^ax: 1|AXButton|Off||0|' || fail "the button Off is enabled"
echo "$out" | grep -q '^ax: pressed' || fail "the press of Water failed"
grep -q '^pressed' "$log" || fail "the button Water did not run its command"
# The elements are in the order of the widgets, from the top of the window.
y() { echo "$out" | grep "^ax: 1|[A-Za-z]*|$1|" | head -1 | awk -F'|' '{split($6, f, ","); print f[2]}'; }
[ "$(y Plants)" -lt "$(y Water)" ] && [ "$(y Water)" -lt "$(y Daily)" ] || fail "the frames are not from the top down"
echo "macos-a11y.sh: passed"
