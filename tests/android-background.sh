#!/bin/sh
# Tests the sound of an Android app in the background (ztcl#1141) on the
# running emulator or device: it bundles tests/android/background.tcl
# with --background audio, starts it, sends the app to the background
# with the Home key, and passes when the service org.ztk.Playback runs in
# the foreground and the engine plays on: its frame advances by at least
# 8 seconds in the 10 seconds after Home. The service is the check: a
# device with the freezer of cached apps (on by default from Android 14)
# freezes an app in the background with no foreground service, and the
# frame stops. An emulator with the freezer off plays on with no service.
#
#   tests/android-background.sh [-s SERIAL] [ztk] [target]
#
# sh on macOS and Linux; Git Bash on Windows (with MSYS_NO_PATHCONV=1).
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
serial=""
if [ "${1:-}" = -s ]; then serial=$2; shift 2; fi
ztk=${1:-zig-out/bin/ztk}
target=${2:-x86_64-linux-android}
pkg=org.ztk.background
adb() { if [ -n "$serial" ]; then "${ADB:-adb}" -s "$serial" "$@"; else "${ADB:-adb}" "$@"; fi; }
mkdir -p zig-out/android-native
"$ztk" bundle -o zig-out/android-native/background.apk --target "$target" --id $pkg --name Background --allow audio,event,channels --background audio tests/android/background.tcl
adb uninstall $pkg > /dev/null 2>&1 || true
adb install zig-out/android-native/background.apk > /dev/null
adb logcat -c
adb shell am start -W -n $pkg/android.app.NativeActivity > /dev/null
log() { adb logcat -d -s ztk:* | tr -d '\r'; }
n=0
until log | grep -q "ztk-android: playing"; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "android-background.sh: the app did not play; the log:" >&2
        log | tail -30 >&2
        exit 1
    fi
    sleep 1
done
sleep 2
last() { log | sed -n 's/.*ztk-android: frame //p' | tail -1; }
adb shell input keyevent KEYCODE_HOME
sleep 1
a=$(last)
sleep 10
b=$(last)
fg=$(adb shell dumpsys activity services $pkg | tr -d '\r' | grep -c 'isForeground=true' || true)
adb uninstall $pkg > /dev/null
echo "android-background.sh: frame $a, then $b 10 s later; foreground services $fg"
[ "$fg" -ge 1 ] || { echo "android-background.sh: org.ztk.Playback is not in the foreground" >&2; exit 1; }
[ $((b - a)) -ge $((48000 * 8)) ] || { echo "android-background.sh: the sound stopped in the background" >&2; exit 1; }
echo "android-background.sh: passed"
