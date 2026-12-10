#!/bin/sh
# Tests the native views of ztk::ios in the iOS Simulator: it runs
# tests/ios/native.tcl, which makes a navigation stack with a form and a
# detail screen, drives the controls with invoke, and prints one line for
# each check. The test passes when each check is ok. It saves a picture
# of the detail screen. It needs Xcode.
# Usage: tests/ios-native.sh [picture.png] [simulator name or UDID]
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
case "$(uname -m)" in
arm64) target=aarch64-ios-simulator ;;
*) target=x86_64-ios-simulator ;;
esac
shot=${1:-zig-out/ios-sim/native.png}
zig build ${ZTK_FORK:+--fork="$ZTK_FORK"}
zig build runtimes -Druntime-targets="$target" ${ZTK_FORK:+--fork="$ZTK_FORK"}
mkdir -p zig-out/ios-sim
app=zig-out/ios-sim/ZtkNative.app
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.native tests/ios/native.tcl
want=${2:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-native.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/native.txt
xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.native >"$log" 2>&1 &
pid=$!
n=0
until grep -q "ztk-ios: ready" "$log" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "ios-native.sh: the app did not get ready; the output:" >&2
        cat "$log" >&2
        kill "$pid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
# The animation of the push ends before the picture.
sleep 2
xcrun simctl io "$udid" screenshot "$shot" >/dev/null 2>&1
xcrun simctl terminate "$udid" org.ztk.native || true
kill "$pid" 2>/dev/null || true
tr -d '\r' <"$log" | sed -n 's/^ztk-ios: //p'
tr -d '\r' <"$log" | grep -q "ztk-ios: done 0 failures" || { echo "ios-native.sh: a check failed" >&2; exit 1; }
echo "ios-native.sh: passed in $want ($udid), picture $shot"
