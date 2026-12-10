#!/bin/sh
# Tests ztcl::location and ztcl::motion in the iOS Simulator
# (src/platform/apple/location.zig, src/platform/ios/motion.zig) with
# tests/ios/location.tcl, and positions that `simctl location` sets:
#
# 1. With the permission, `get` gives one reading at the set position.
# 2. With the permission, `watch` gives a reading, and a new one after
#    the position moves.
# 3. With the permission revoked, `get` gives the error `denied`.
# 4. The Simulator has no motion sensor and no compass: `has` gives 0
#    for each, and `watch` gives an error.
#
# It needs Xcode.
# Usage: tests/ios-location.sh [simulator name or UDID]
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
app=zig-out/ios-sim/ZtkLocation.app
id=org.ztk.location
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id "$id" --allow location,sensors,event,env --ios-plist tests/ios/location.plist tests/ios/location.tcl
want=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-location.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
fail=0

# run MODE LOG [MOVE]: runs the app with ZTK_LOCATION_TEST=MODE until it
# ends; with MOVE, sets the position MOVE 5 s after the start.
run() {
    SIMCTL_CHILD_ZTK_LOCATION_TEST="$1" \
        xcrun simctl launch --console-pty --terminate-running-process "$udid" "$id" >"$2" 2>&1 &
    pid=$!
    if [ $# -gt 2 ]; then sleep 5; xcrun simctl location "$udid" set "$3"; fi
    n=0
    until grep -q "location: done" "$2" 2>/dev/null; do
        n=$((n + 1))
        [ "$n" -lt 40 ] || { echo "ios-location.sh: the app did not end; the output:" >&2; cat "$2" >&2; exit 1; }
        sleep 1
    done
    kill "$pid" 2>/dev/null || true
    tr -d '\r' < "$2" | grep "^location "
}
# check LOG PATTERN: a line of LOG matches PATTERN.
check() { if tr -d '\r' < "$1" | grep -q "$2"; then echo "ok $2"; else echo "FAIL $1: want $2"; fail=1; fi; }

xcrun simctl privacy "$udid" grant location "$id"
xcrun simctl location "$udid" set 48.85837,2.29448
run get zig-out/ios-sim/location-get.txt
check zig-out/ios-sim/location-get.txt "^location status permission granted enabled 1$"
check zig-out/ios-sim/location-get.txt "^location reading 48.85837 2.29448 "

run watch zig-out/ios-sim/location-watch.txt 51.50073,-0.12463
check zig-out/ios-sim/location-watch.txt "^location reading 48.85837 2.29448 "
check zig-out/ios-sim/location-watch.txt "^location reading 51.50073 -0.12463 "

xcrun simctl privacy "$udid" revoke location "$id"
run get zig-out/ios-sim/location-denied.txt
check zig-out/ios-sim/location-denied.txt "^location status permission denied enabled 1$"
check zig-out/ios-sim/location-denied.txt "^location error denied$"

run motion zig-out/ios-sim/location-motion.txt
check zig-out/ios-sim/location-motion.txt "^location has 0 0 0 0$"
check zig-out/ios-sim/location-motion.txt "^location watch the gyroscope is not available on this platform$"

xcrun simctl location "$udid" clear
xcrun simctl uninstall "$udid" "$id"
[ "$fail" -eq 0 ] && echo "ios-location.sh: passed"
exit "$fail"
