#!/bin/sh
# Tests a turn of the device in the iOS Simulator: tests/ios/rotate.tcl
# turns to landscape, portrait, and the other landscape (ZTK_TEST_TURNS of
# src/platform/ios/uikit.zig), and after each turn a tap lands at a known
# point (ZTK_TEST_TAPS). After each turn the window must have the size of
# the screen, the side panel of its <Configure> binding must be beside the
# canvas in landscape and under it in portrait, and the tap must reach the
# canvas at the point of the tap. A picture of each turn goes to
# zig-out/ios-sim/rotate-N.png. It needs Xcode.
# Usage: tests/ios-rotate.sh [simulator name or UDID]
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
case "$(uname -m)" in
arm64) target=aarch64-ios-simulator ;;
*) target=x86_64-ios-simulator ;;
esac
zig build ${ZTK_FORK:+--fork="$ZTK_FORK"}
zig build runtimes -Druntime-targets="$target" ${ZTK_FORK:+--fork="$ZTK_FORK"}
mkdir -p zig-out/ios-sim
app=zig-out/ios-sim/ZtkRotate.app
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.rotate tests/ios/rotate.tcl
want=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-rotate.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/rotate.txt
# Turns at 2, 5, and 8 s; a tap 1.5 s after each turn, at 60,40 of the
# view: the canvas is at the top left in each layout.
SIMCTL_CHILD_ZTK_TEST_TURNS="landscapeLeft portrait landscapeRight" \
SIMCTL_CHILD_ZTK_TEST_TAPS="@2500 60,40 @2600 60,40 @2600 60,40" \
    xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.rotate >"$log" 2>&1 &
pid=$!
for n in 1 2 3; do
    sleep 3
    xcrun simctl io "$udid" screenshot "zig-out/ios-sim/rotate-$n.png" >/dev/null 2>&1 || true
done
n=0
until grep -q "rotate: done" "$log" 2>/dev/null; do
    n=$((n + 1))
    [ "$n" -lt 30 ] || { echo "ios-rotate.sh: the app did not end; the output:" >&2; cat "$log" >&2; exit 1; }
    sleep 1
done
xcrun simctl terminate "$udid" org.ztk.rotate 2>/dev/null || true
kill "$pid" 2>/dev/null || true
xcrun simctl uninstall "$udid" org.ztk.rotate
tr -d '\r' < "$log" | grep "rotate:"
fail=0
# check KIND N PATTERN: the Nth line "rotate: KIND" (a repeated line
# counts once) matches PATTERN.
check() { if tr -d '\r' < "$log" | grep "rotate: $1" | uniq | sed -n "${2}p" | grep -q "$3"; then echo "ok $1 $2"; else echo "FAIL $1 $2: want $3"; fail=1; fi; }
# The sizes in turn: portrait at the start, then landscape, portrait, and
# landscape. In landscape the panel is right of the canvas (x > 0, y 0);
# in portrait it is under it (x 0, y > 0).
check size 1 "tall 1 side 0,[1-9]"
check size 2 "tall 0 side [1-9][0-9]*,0 "
check size 3 "tall 1 side 0,[1-9]"
check size 4 "tall 0 side [1-9][0-9]*,0 "
# Each tap reaches the canvas at the point of the tap.
check tap 1 "tap 60,40 in"
check tap 2 "tap 60,40 in"
check tap 3 "tap 60,40 in"
[ "$fail" -eq 0 ] && echo "ios-rotate.sh: passed"
exit "$fail"
