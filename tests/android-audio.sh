#!/bin/sh
# Tests the sound output of an Android app on the running emulator or
# device (ztcl#1140): it bundles tests/android/audio.tcl with --allow
# audio,event,channels, runs it, and passes when each check of the app is
# ok. The app plays a quiet sine through `ztcl::audio configure -device
# default` (AAudio), and the position of the engine must advance with the
# clock. Then it opens the output again with `-category alarm`, and the
# players of the system must show that output with the usage of an alarm. It needs the runtime of the target next to the ztk program and
# adb.
#
#   tests/android-audio.sh [-s SERIAL] [ztk] [target]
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
pkg=org.ztk.audio
adb() { if [ -n "$serial" ]; then "${ADB:-adb}" -s "$serial" "$@"; else "${ADB:-adb}" "$@"; fi; }
mkdir -p zig-out/android-native
"$ztk" bundle -o zig-out/android-native/audio.apk --target "$target" --id $pkg --name Audio --allow audio,event,channels tests/android/audio.tcl
adb uninstall $pkg > /dev/null 2>&1 || true
adb install zig-out/android-native/audio.apk > /dev/null
adb logcat -c
adb shell am start -W -n $pkg/android.app.NativeActivity > /dev/null
log() { adb logcat -d -s ztk:* | tr -d '\r'; }
n=0
until log | grep -q "ztk-android: ready"; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "android-audio.sh: the app did not get ready; the log:" >&2
        log | tail -30 >&2
        exit 1
    fi
    sleep 1
done
log | sed -n 's/.*ztk-android: //p'
fail=0
log | grep -q "ztk-android: done 0 failures" || fail=1
# The second output of the app has the usage of an alarm (ztcl#2668).
if log | grep -q "ztk-android: alarm played"; then
    if adb shell dumpsys audio | tr -d '\r' | grep "package:$pkg" | grep -q "usage=USAGE_ALARM"; then
        echo "android-audio.sh: ok the alarm has the usage of an alarm"
    else
        echo "android-audio.sh: FAIL the alarm has no usage of an alarm" >&2
        fail=1
    fi
fi
adb uninstall $pkg > /dev/null
[ $fail = 0 ] || { echo "android-audio.sh: a check failed" >&2; exit 1; }
echo "android-audio.sh: passed"
