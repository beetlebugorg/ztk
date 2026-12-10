#!/bin/sh
# Tests ztk::snapshot of a native screen of ztk::ios in the iOS Simulator
# (ztk#1571): it runs tests/ios/snapshot.tcl, which shows a list screen
# with three rows and prints the PNG of `ztk::snapshot .`. The test passes
# when each check of the app is ok and the PNG has the size of a
# screenshot of the Simulator, in device pixels. It keeps the PNG.
# Usage: tests/ios-snapshot.sh [picture.png] [simulator name or UDID]
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
case "$(uname -m)" in
arm64) target=aarch64-ios-simulator ;;
*) target=x86_64-ios-simulator ;;
esac
shot=${1:-zig-out/ios-sim/snapshot.png}
zig build ${ZTK_FORK:+--fork="$ZTK_FORK"}
zig build runtimes -Druntime-targets="$target" ${ZTK_FORK:+--fork="$ZTK_FORK"}
mkdir -p zig-out/ios-sim
app=zig-out/ios-sim/ZtkSnapshot.app
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.snapshot tests/ios/snapshot.tcl
want=${2:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-snapshot.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/snapshot.txt
xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.snapshot >"$log" 2>&1 &
pid=$!
n=0
until grep -q "ztk-ios: ready" "$log" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "ios-snapshot.sh: the app did not get ready; the output:" >&2
        cat "$log" >&2
        kill "$pid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
screen=zig-out/ios-sim/snapshot-screen.png
xcrun simctl io "$udid" screenshot "$screen" >/dev/null 2>&1
xcrun simctl terminate "$udid" org.ztk.snapshot || true
kill "$pid" 2>/dev/null || true
tr -d '\r' <"$log" | sed -n 's/^ztk-png: //p' | base64 -d >"$shot"
tr -d '\r' <"$log" | sed -n 's/^ztk-ios: //p'
tr -d '\r' <"$log" | grep -q "ztk-ios: done 0 failures" || { echo "ios-snapshot.sh: a check failed" >&2; exit 1; }
size() { sips -g pixelWidth -g pixelHeight "$1" | awk '/pixel/ { printf "%s ", $2 }'; }
[ "$(size "$shot")" = "$(size "$screen")" ] || { echo "ios-snapshot.sh: the snapshot is $(size "$shot"), the screen $(size "$screen")" >&2; exit 1; }
echo "ios-snapshot.sh: passed in $want ($udid), picture $shot"
