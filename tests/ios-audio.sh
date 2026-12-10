#!/bin/sh
# Tests the sound output of an iOS app in the iOS Simulator (ztcl#1140):
# it bundles tests/ios/audio.tcl with --allow audio,event,channels, runs it, and
# passes when each check of the app is ok. The app plays a quiet sine
# through `ztcl::audio configure -device default`, and the position of
# the engine must advance with the clock. The Info.plist of the app must
# have UIBackgroundModes audio, from --background audio.
# Usage: tests/ios-audio.sh [simulator name or UDID]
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
app=zig-out/ios-sim/ZtkAudio.app
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.audio --allow audio,event,channels --background audio tests/ios/audio.tcl
# The bundle asks for the sound in the background (ztcl#1141).
grep -A1 UIBackgroundModes "$app/Info.plist" | grep -q "<string>audio</string>" || { echo "ios-audio.sh: no UIBackgroundModes audio in Info.plist" >&2; exit 1; }
want=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-audio.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/audio.txt
xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.audio >"$log" 2>&1 &
pid=$!
n=0
until grep -q "ztk-ios: ready" "$log" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "ios-audio.sh: the app did not get ready; the output:" >&2
        cat "$log" >&2
        kill "$pid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
xcrun simctl terminate "$udid" org.ztk.audio || true
kill "$pid" 2>/dev/null || true
tr -d '\r' <"$log" | sed -n 's/^ztk-ios: //p'
tr -d '\r' <"$log" | grep -q "ztk-ios: done 0 failures" || { echo "ios-audio.sh: a check failed" >&2; exit 1; }
echo "ios-audio.sh: passed in $want ($udid)"
