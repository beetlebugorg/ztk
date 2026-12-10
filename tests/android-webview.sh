#!/bin/sh
# Runs the contract of ztk::webview (tests/webview/contract.tcl) on the
# running Android emulator or device, on the engine of android.webkit.WebView
# (src/webview/android.zig). The script is an app of ztk bundle with the
# grant webview; it prints one line for each check and a last line with
# the counts, which go to the log of the app. The input checks of
# tests/webview/input.tcl do not run: the page gets the touches of
# Android in its own window. It needs the runtime of the target next to
# the ztk program and adb, as tests/android-native.sh does.
#
#   tests/android-webview.sh [-s SERIAL] [ztk] [target]
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
serial=""
if [ "${1:-}" = -s ]; then serial=$2; shift 2; fi
ztk=${1:-zig-out/bin/ztk}
target=${2:-x86_64-linux-android}
pkg=org.ztk.webview
adb() { if [ -n "$serial" ]; then "${ADB:-adb}" -s "$serial" "$@"; else "${ADB:-adb}" "$@"; fi; }
out=zig-out/android-webview
mkdir -p $out
"$ztk" bundle -o $out/webview.apk --target "$target" --id $pkg --name Webview --allow webview tests/webview/contract.tcl
adb uninstall $pkg > /dev/null 2>&1 || true
adb install $out/webview.apk > /dev/null
adb logcat -c
adb shell am start -W -n $pkg/android.app.NativeActivity > /dev/null
# API 35 prints threadtime by default: brief gives `I/ztk ( PID): TEXT`.
log() { adb logcat -d -v brief -s ztk:* | tr -d '\r' | sed -n 's/^[^:]*: //p'; }
# wait_line LINE: waits up to 120 s for a line of the app that starts with LINE.
wait_line() {
    n=0
    until log | grep -q "^$1"; do
        n=$((n + 1))
        if [ "$n" -gt 120 ]; then
            echo "android-webview.sh: no line \"$1\"; the log:" >&2
            log | tail -30 >&2
            adb uninstall $pkg > /dev/null 2>&1 || true
            exit 1
        fi
        sleep 1
    done
}
# The app shows the page for 3 s after its checks, before it ends.
wait_line "webview shown"
adb exec-out screencap -p > $out/webview.png
wait_line "webview contract:"
log | grep -E '^(ok|FAIL|skip|engine:)' || true
counts=$(log | grep "^webview contract:" | tail -1)
echo "$counts"
adb uninstall $pkg > /dev/null
case "$counts" in
*" 0 fail") echo "PASS: ztk::webview on Android, picture $out/webview.png" ;;
*) echo "FAIL: ztk::webview on Android"; exit 1 ;;
esac
