#!/bin/sh
# Tests ztk::snapshot of a native screen of ztk::android on the running
# emulator or device (ztk#1571): it runs tests/android/snapshot.tcl,
# which shows a list screen with three rows and prints the PNG of
# `ztk::snapshot .`. The test passes when each check of the app is ok and
# the PNG has the size of the window of the views. It keeps the PNG. It
# needs the runtime of the target next to the ztk program and adb.
#
#   tests/android-snapshot.sh [-s SERIAL] [ztk] [target] [picture.png]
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
shot=${3:-zig-out/android-native/snapshot.png}
pkg=org.ztk.snapshot
adb() { if [ -n "$serial" ]; then "${ADB:-adb}" -s "$serial" "$@"; else "${ADB:-adb}" "$@"; fi; }
mkdir -p zig-out/android-native
"$ztk" bundle -o zig-out/android-native/snapshot.apk --target "$target" --id $pkg --name Snapshot tests/android/snapshot.tcl
adb uninstall $pkg > /dev/null 2>&1 || true
adb install zig-out/android-native/snapshot.apk > /dev/null
adb logcat -c
# The PNG is many lines: a large buffer keeps each of them.
adb logcat -G 16M > /dev/null 2>&1 || true
adb shell am start -W -n $pkg/android.app.NativeActivity > /dev/null
log() { adb logcat -d -s ztk:* | tr -d '\r'; }
n=0
until log | grep -q "ztk-android: ready"; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "android-snapshot.sh: the app did not get ready; the log:" >&2
        log | grep -v ztk-png | tail -30 >&2
        exit 1
    fi
    sleep 1
done
log | sed -n 's/.*ztk-png: //p' | base64 -d > "$shot"
log | sed -n 's/.*ztk-android: //p'
fail=0
log | grep -q "ztk-android: done 0 failures" || fail=1
size=$(log | sed -n 's/.*ztk-android: size //p')
adb uninstall $pkg > /dev/null
[ $fail = 0 ] || { echo "android-snapshot.sh: a check failed" >&2; exit 1; }
got=$(python3 -I -c 'import struct,sys; d=open(sys.argv[1],"rb").read(24); print("%dx%d" % struct.unpack(">II", d[16:24]))' "$shot")
[ "$got" = "$size" ] || { echo "android-snapshot.sh: the PNG of the log is $got, the app made $size" >&2; exit 1; }
echo "android-snapshot.sh: passed, picture $shot ($size)"
