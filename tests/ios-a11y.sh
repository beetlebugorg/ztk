#!/bin/sh
# Tests the elements that VoiceOver gets for the Tk widgets of an iOS app
# (src/platform/ios/access.zig) in the iOS Simulator. The Simulator has no
# VoiceOver, so the app writes its elements (ZTK_TEST_A11Y) and activates
# one as a double tap of VoiceOver does (ZTK_TEST_A11Y_ACTIVATE). It needs
# Xcode.
# Usage: tests/ios-a11y.sh [simulator name or UDID]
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
app=zig-out/ios-sim/ZtkA11y.app
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.a11y tests/ios/a11y.tcl
want=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-a11y.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/a11y.txt
SIMCTL_CHILD_ZTK_TEST_A11Y=1 SIMCTL_CHILD_ZTK_TEST_A11Y_ACTIVATE=Water xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.a11y >"$log" 2>&1 &
pid=$!
n=0
until grep -q "ztk-ios: ready" "$log" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "ios-a11y.sh: the app did not get ready; the output:" >&2
        cat "$log" >&2
        kill "$pid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
xcrun simctl terminate "$udid" org.ztk.a11y || true
kill "$pid" 2>/dev/null || true
out=$(tr -d '\r' <"$log")
echo "$out" | grep '^a11y: '
fail() { echo "ios-a11y.sh: $1" >&2; exit 1; }
# label|value|traits|frame. The traits of UIKit: button 1, selected 8,
# static text 64, not enabled 256; a toggle button has a trait of its own.
echo "$out" | grep -q '^a11y: Plants||64|' || fail "no static text Plants"
echo "$out" | grep -q '^a11y: Water||1|' || fail "no button Water"
# The traits are 64 bits (the toggle button is 1 << 53): an exact test.
bits() { echo "$out" | grep -E "^a11y: $1\\|" | head -1 | cut -d'|' -f3; }
has() { python3 -I -c "import sys; sys.exit(0 if int(sys.argv[1]) & int(sys.argv[2]) == int(sys.argv[2]) else 1)" "$1" "$2"; }
has "$(bits Daily)" 9 || fail "Daily is no selected button"
# An entry with no name takes the text of the label next to it (ztk#2337).
echo "$out" | grep -q '^a11y: Plants|Fern|' || fail "no entry Plants with the value Fern"
has "$(bits Off)" 256 || fail "Off is enabled"
echo "$out" | grep -q '^a11y: activated' || fail "the activation of Water failed"
echo "$out" | grep -q '^ztk-ios: pressed' || fail "the button Water did not run its command"
echo "ios-a11y.sh: passed in $want ($udid)"
