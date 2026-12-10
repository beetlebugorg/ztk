#!/bin/sh
# Tests the live resize of a macOS window (ztk#1938, step 4): a drag of
# the edge shows at each step a frame of the new size, laid out and drawn
# before the window shows that size. It starts tests/macos/live-resize.tcl
# with ZTK_RESIZE_TRACE=1, which prints a line for each frame that shows,
# drags the bottom right corner with tools/macos/drag-corner.swift, and
# reads the trace:
#   - each frame of the drag draws on the main thread and presents in the
#     Core Animation transaction of the new size (main=1 txn=1), so the
#     window shows no stretched frame and no old one;
#   - each frame has the size of the window at its time, during the drag
#     and after it.
# The drag moves the real mouse and needs the permission of Accessibility
# for the terminal, so the test runs by hand, as tests/macos-a11y.sh does.
# Usage: tests/macos-live-resize.sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
zig build ${ZTK_FORK:+--fork="$ZTK_FORK"}
mkdir -p zig-out/macos
swiftc -O tools/macos/drag-corner.swift -o zig-out/macos/drag-corner
log=zig-out/macos/live-resize.txt
ZTK_RESIZE_TRACE=1 zig-out/bin/ztk tests/macos/live-resize.tcl >"$log" 2>&1 &
pid=$!
sleep 2.5
zig-out/macos/drag-corner "$pid" 220 140 60
wait "$pid" || true
fail() { echo "macos-live-resize.sh: $1" >&2; exit 1; }
total=$(grep -c '^resize-trace' "$log" || true)
live=$(grep -c '^resize-trace .* live=1' "$log" || true)
echo "macos-live-resize.sh: $total frames, $live in the drag"
[ "$live" -ge 20 ] || fail "only $live frames in the drag: no drag, or no permission of Accessibility"
grep '^resize-trace .* live=1' "$log" | grep -v 'main=1 live=1 txn=1' | head -3 | grep . && fail "a frame of the drag did not draw in the transaction"
grep '^resize-trace' "$log" | awk '{ split($5, f, "="); split($6, w, "="); if (f[2] != w[2]) { print; bad = 1 } } END { exit bad }' || fail "a frame with a size other than the window"
echo "macos-live-resize.sh: passed"
