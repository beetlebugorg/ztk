#!/bin/sh
# Tests the host of ztcl::device in the iOS Simulator
# (src/platform/apple/device.zig) with tests/ios/device.tcl:
#
# 1. `battery` gives level -1 and the state unknown: the Simulator has no
#    battery.
# 2. `network` gives a connected state.
# 3. `haptic` gives no error, with no feedback in the Simulator.
# 4. `vibrate` gives `unavailable`: the Simulator has no haptic hardware.
# 5. A watch of the battery and of the network each gives a first
#    reading, and `cancel` ends them.
#
# It needs Xcode.
# Usage: tests/ios-device.sh [simulator name or UDID]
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
app=zig-out/ios-sim/ZtkDevice.app
id=org.ztk.device
log=zig-out/ios-sim/device.txt
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id "$id" --allow device,event tests/ios/device.tcl
want=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-device.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
xcrun simctl launch --console-pty --terminate-running-process "$udid" "$id" >"$log" 2>&1 &
pid=$!
n=0
until grep -q "device: done" "$log" 2>/dev/null; do
    n=$((n + 1))
    [ "$n" -lt 40 ] || { echo "ios-device.sh: the app did not end; the output:" >&2; cat "$log" >&2; exit 1; }
    sleep 1
done
kill "$pid" 2>/dev/null || true
tr -d '\r' < "$log" | grep "^device "
fail=0
check() { if tr -d '\r' < "$log" | grep -q "$1"; then echo "ok $1"; else echo "FAIL: want $1"; fail=1; fi; }
check "^device battery level -1 state unknown$"
check "^device network connected 1 type [a-z]* metered [01] constrained [01]$"
check "^device haptic $"
check "^device vibrate error vibration is not available on this platform$"
check "^device watch battery level -1 state unknown$"
check "^device watch network connected 1 "
check "^device cancel ok$"
xcrun simctl uninstall "$udid" "$id"
[ "$fail" -eq 0 ] && echo "ios-device.sh: passed"
exit "$fail"
