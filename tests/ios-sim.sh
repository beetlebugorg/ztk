#!/bin/sh
# Builds the ztk program for the iOS Simulator, makes an app of
# tests/ios/main.tcl with ztk bundle, installs the app in a simulator,
# starts it, taps its button three times through ZTK_TEST_TAPS, and
# saves a screenshot, with the Metal renderer and with the CPU renderer.
# It needs Xcode.
# Usage: tests/ios-sim.sh [screenshot.png] [simulator name]
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
shot=${1:-zig-out/ios-sim.png}
case "$(uname -m)" in
arm64) target=aarch64-ios-simulator ;;
*) target=x86_64-ios-simulator ;;
esac
zig build ${ZTK_FORK:+--fork="$ZTK_FORK"}
zig build runtimes -Druntime-targets="$target" ${ZTK_FORK:+--fork="$ZTK_FORK"}
app=zig-out/ios-sim/ZtkTest.app
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.test tests/ios/main.tcl
name=${2:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$name (" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-sim.sh: no simulator \"$name\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/console.txt
launch() {
    SIMCTL_CHILD_ZTK_TEST_TAPS="200,330 200,330 200,330" xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.test >"$log" 2>&1 &
    pid=$!
}
launch
# The first start of an app on a new simulator of a runner can take more
# than a minute, and a launch there can also print nothing at all. So
# the script waits up to 3 minutes, and it starts the app again once when
# the app printed nothing in the first minute. When the app does not
# start, the log of the system for the app tells why.
n=0
until grep -q "ztk-ios: ready" "$log" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" = 60 ] && [ ! -s "$log" ]; then
        echo "ios-sim.sh: no output after 60 s; starting the app again" >&2
        kill "$pid" 2>/dev/null || true
        launch
    fi
    if [ "$n" -gt 180 ]; then
        echo "ios-sim.sh: the app did not start; its output:" >&2
        cat "$log" >&2
        echo "ios-sim.sh: the log of the system for ZtkTest:" >&2
        xcrun simctl spawn "$udid" log show --last 4m --style compact --predicate 'process == "ZtkTest" OR eventMessage CONTAINS "org.ztk.test"' 2>&1 | tail -60 >&2 || true
        kill "$pid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
# Three taps on the button of the app (ZTK_TEST_TAPS of the UIKit
# backend) raise the count to 3.
n=0
until grep -q "ztk-ios: count 3" "$log" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 20 ]; then
        echo "ios-sim.sh: the taps did not reach the button; the output:" >&2
        cat "$log" >&2
        kill "$pid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
sleep 1
xcrun simctl io "$udid" screenshot "$shot" >/dev/null
grep "ztk-ios:" "$log"
xcrun simctl terminate "$udid" org.ztk.test || true
kill "$pid" 2>/dev/null || true
grep -q "ztk: renderer metal" "$log" || { echo "ios-sim.sh: the app did not draw with Metal" >&2; exit 1; }

# The same app with the CPU renderer (ZTK_RENDERER=cpu).
plog=zig-out/ios-sim/cpu.txt
SIMCTL_CHILD_ZTK_RENDERER=cpu SIMCTL_CHILD_ZTK_TEST_TAPS="200,330 200,330 200,330" xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.test >"$plog" 2>&1 &
ppid_=$!
n=0
until grep -q "ztk-ios: count 3" "$plog" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 30 ]; then
        echo "ios-sim.sh: the app with the CPU renderer did not count to 3; the output:" >&2
        cat "$plog" >&2
        kill "$ppid_" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
sleep 1
xcrun simctl io "$udid" screenshot "${shot%.png}-cpu.png" >/dev/null
xcrun simctl terminate "$udid" org.ztk.test || true
kill "$ppid_" 2>/dev/null || true
grep -q "ztk: renderer cpu: ZTK_RENDERER is cpu" "$plog" || { echo "ios-sim.sh: no line of the CPU renderer" >&2; exit 1; }

# The canvas app turns to landscape at a zoom of 2. A tap at the point
# (400, 200) of UIKit is the point (200, 100) of the canvas.
capp=zig-out/ios-sim/ZtkCanvas.app
rm -rf "$capp"
zig-out/bin/ztk bundle -o "$capp" --target "$target" --id org.ztk.canvas tests/ios/canvas.tcl
xcrun simctl install "$udid" "$capp"
clog=zig-out/ios-sim/canvas.txt
SIMCTL_CHILD_ZTK_TEST_TAPS="400,200" xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.canvas >"$clog" 2>&1 &
cpid=$!
n=0
until grep -q "ztk-ios: release" "$clog" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 30 ]; then
        echo "ios-sim.sh: the tap did not reach the canvas; the output:" >&2
        cat "$clog" >&2
        kill "$cpid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
grep "ztk-ios:" "$clog"
xcrun simctl terminate "$udid" org.ztk.canvas || true
kill "$cpid" 2>/dev/null || true
for want in "ztk-ios: press 200 100" "ztk-ios: finger 0 200 100" "ztk-ios: release 200 100"; do
    grep -q "$want" "$clog" || { echo "ios-sim.sh: no line \"$want\"" >&2; exit 1; }
done

# ztk --ios: the script runs in the same simulator, and its output comes
# to the terminal.
rlog=zig-out/ios-sim/run.txt
ZTK_IOS_NO_OPEN=1 zig-out/bin/ztk --ios --device "$udid" tests/ios/run.tcl tests/ios/main.tcl >"$rlog" 2>&1
grep -q "ztk-ios: run 1" "$rlog" || { echo "ios-sim.sh: ztk --ios gave no line of the script; the output:" >&2; cat "$rlog" >&2; exit 1; }
grep "ztk-ios:" "$rlog"

# The soft keyboard: a tap on the entry opens it, and ZTK_TEST_TEXT types
# through the methods of UITextInput that the keyboard calls: keys,
# marked text, and a replace of a range, as autocorrect does. Return moves
# the focus away, and the keyboard closes.
kapp=zig-out/ios-sim/ZtkKeys.app
rm -rf "$kapp"
zig-out/bin/ztk bundle -o "$kapp" --target "$target" --id org.ztk.keys tests/ios/keyboard.tcl
xcrun simctl install "$udid" "$kapp"
klog=zig-out/ios-sim/keyboard.txt
SIMCTL_CHILD_ZTK_TEST_TAPS="200,140" SIMCTL_CHILD_ZTK_TEST_TEXT="hé|llo|<BS>|<BS>|y|<MARK:ka>|<UNMARK>|<REPLACE:0:2:HE>|<NL>" xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.keys >"$klog" 2>&1 &
kpid=$!
n=0
until tr -d '\r' <"$klog" | grep -q "ztk-ios: keyboard 0$"; do
    n=$((n + 1))
    if [ "$n" -gt 30 ]; then
        echo "ios-sim.sh: the keyboard did not open and close; the output:" >&2
        cat "$klog" >&2
        kill "$kpid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
xcrun simctl terminate "$udid" org.ztk.keys || true
kill "$kpid" 2>/dev/null || true
tr -d '\r' <"$klog" | grep "ztk-ios:"
tr -d '\r' <"$klog" | grep -q "ztk-ios: keyboard [1-9]" || { echo "ios-sim.sh: no keyboard inset" >&2; exit 1; }
for want in "ztk-ios: text héllo" "ztk-ios: text hél" "ztk-ios: text hélyka" "ztk-ios: return HElyka"; do
    tr -d '\r' <"$klog" | grep -qx "$want" || { echo "ios-sim.sh: no line \"$want\"" >&2; exit 1; }
done
echo "simulator: $name ($udid), screenshot: $shot"
