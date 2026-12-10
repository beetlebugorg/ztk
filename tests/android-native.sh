#!/bin/sh
# Tests the native views of ztk::android on the running emulator or
# device: it runs tests/android/native.tcl, which makes a navigation
# stack with a form and a detail screen, drives the controls with
# invoke, and prints one line for each check. The test passes when each
# check is ok. It saves a picture of the detail screen. It needs the
# runtime of the target next to the ztk program and adb.
#
#   tests/android-native.sh [-s SERIAL] [ztk] [target] [picture.png]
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
shot=${3:-zig-out/android-native/native.png}
pkg=org.ztk.native
adb() { if [ -n "$serial" ]; then "${ADB:-adb}" -s "$serial" "$@"; else "${ADB:-adb}" "$@"; fi; }
mkdir -p zig-out/android-native
"$ztk" bundle -o zig-out/android-native/native.apk --target "$target" --id $pkg --name Native tests/android/native.tcl
adb uninstall $pkg > /dev/null 2>&1 || true
adb install zig-out/android-native/native.apk > /dev/null
adb logcat -c
adb shell am start -W -n $pkg/android.app.NativeActivity > /dev/null
log() { adb logcat -d -s ztk:* | tr -d '\r'; }
n=0
until log | grep -q "ztk-android: ready"; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "android-native.sh: the app did not get ready; the log:" >&2
        log | tail -30 >&2
        exit 1
    fi
    sleep 1
done
sleep 1
adb exec-out screencap -p > "$shot"
log | sed -n 's/.*ztk-android: //p'
fail=0
log | grep -q "ztk-android: done 0 failures" || fail=1
adb uninstall $pkg > /dev/null
[ $fail = 0 ] || { echo "android-native.sh: a check failed" >&2; exit 1; }
echo "android-native.sh: passed, picture $shot"
