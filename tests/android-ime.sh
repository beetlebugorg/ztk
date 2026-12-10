#!/bin/sh
# Checks the soft keyboard as a text editor (ztk#1538) in the emulator:
# taps on the keys of Gboard type a word with a typo, the space corrects
# it, a swipe over the keys types a word, and Backspace deletes. Each edit
# goes through org.ztk.Input (src/platform/android/ime.zig), not through
# key events. The places of the keys are those of Gboard in portrait on a
# screen of 1080x2400, so the script runs only on such an emulator.
#   tests/android-ime.sh [-s SERIAL] [ZTK] [TARGET]
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
serial=""
if [ "${1:-}" = -s ]; then serial=$2; shift 2; fi
ztk=${1:-zig-out/bin/ztk}
target=${2:-aarch64-linux-android}
pkg=org.ztk.imetest
out=zig-out/android-ime
mkdir -p "$out"
adb() { if [ -n "$serial" ]; then "${ADB:-adb}" -s "$serial" "$@"; else "${ADB:-adb}" "$@"; fi; }
if [ "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" != 1 ] || ! adb shell wm size | grep -q 1080x2400 || ! adb shell settings get secure default_input_method | grep -q latin; then
    echo "SKIP: tests/android-ime.sh needs an emulator of 1080x2400 with Gboard"
    exit 0
fi
"$ztk" bundle -o "$out/ime.apk" --target "$target" --id $pkg --name ime tests/android/ime.tcl
adb install -r "$out/ime.apk" > /dev/null
trap 'adb uninstall $pkg > /dev/null' EXIT
fail=0
state() { adb logcat -d -s ztk:I | tr -d '\r' | grep 'ime:' | tail -1 | sed 's/.*ime: //'; }
check() {
    s=$(state)
    if [ "$s" = "$2" ]; then echo "ok: $1"; else echo "FAIL: $1: $s, want $2"; fail=1; fi
}
tap() { adb shell input tap "$1" "$2"; sleep 0.4; }
adb shell am force-stop $pkg
adb logcat -c
adb shell am start -W -n $pkg/android.app.NativeActivity > /dev/null
sleep 3
tap 540 300
sleep 2
shown=$(adb shell dumpsys input_method | tr -d '\r' | grep -c 'mServedView=org.ztk.Field' || true)
if [ "$shown" -gt 0 ]; then echo "ok: connection"; else echo "FAIL: connection: no org.ztk.Field"; fail=1; fi
# A tip of Gboard can cover the keys at its first show.
tap 60 1450
tap 646 1870; tap 272 1715; tap 967 1870; tap 914 1715
sleep 1
check letters "entry {helo} cursor 4"
tap 593 2180
sleep 1
check correction "entry {hello } cursor 6"
adb shell input swipe 165 1715 914 1715 400
sleep 1.5
r=$(state)
case "$r" in "entry {hello "?*"} cursor "*) echo "ok: swipe ($r)" ;; *) echo "FAIL: swipe: $r"; fail=1 ;; esac
tap 993 2026
sleep 1
r2=$(state)
if [ "$r2" != "$r" ]; then echo "ok: backspace ($r2)"; else echo "FAIL: backspace: $r2"; fail=1; fi
adb exec-out screencap -p > "$out/ime.png"
exit $fail
