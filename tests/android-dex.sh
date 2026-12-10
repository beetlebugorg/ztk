#!/bin/sh
# Checks classes.dex of `ztk bundle` (src/bundle/dexztk.zig) on the
# running emulator or device: tests/android/dexprobe.c loads the classes
# through the class loader of the activity, registers their native
# methods, and shows a Button, a Switch, and a ListView of Android with
# the listeners and the adapter of the dex, and a SurfaceView. A tap on
# each view must reach the native methods, and native code must draw in
# the surface of the SurfaceView, among the views, as the Tk surface of
# a screen of native views would. It needs ANDROID_NDK_HOME and adb, as
# tests/android-apk.sh does.
#
#   tests/android-dex.sh [ztk] [target]
#
# The screenshot goes to zig-out/android-dex.png.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
ztk=${1:-zig-out/bin/ztk}
target=${2:-x86_64-linux-android}
adb=${ADB:-adb}
case $target in
x86_64-linux-android) clang_target=x86_64-linux-android29 ;;
aarch64-linux-android) clang_target=aarch64-linux-android29 ;;
*) echo "unknown target $target"; exit 2 ;;
esac
: "${ANDROID_NDK_HOME:?set ANDROID_NDK_HOME to the folder of the NDK}"
bin=$(ls -d "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin | head -1)
clang=$bin/clang
[ -x "$clang" ] || clang=$bin/clang.exe
work=zig-out/android-dex
rm -rf "$work"
mkdir -p "$work/app"
echo 'puts hello' > "$work/app/main.tcl"
"$clang" --target=$clang_target -O1 -Wall -shared -fPIC -Wl,-z,max-page-size=16384 \
    tests/android/dexprobe.c -o "$work/libdexprobe.so" -landroid -llog
"$ztk" bundle -o "$work/DexProbe.apk" --target "$target" --runner "$work/libdexprobe.so" \
    --id org.ztk.dexprobe "$work/app/main.tcl"
"$adb" uninstall org.ztk.dexprobe > /dev/null 2>&1 || true
"$adb" install "$work/DexProbe.apk" > /dev/null
"$adb" logcat -c
"$adb" shell am start -W -n org.ztk.dexprobe/android.app.NativeActivity > /dev/null
sleep 3
log() { "$adb" logcat -d -s ztk-dex:I AndroidRuntime:E | tr -d '\r'; }
fail=0
check() { if log | grep -q "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi; }
check "the classes load" "loaded org.ztk.Adapter"
check "the native methods register" "registered"
check "the views show" "views shown"
check "the adapter gives the rows" "view id 44 pos 2"
"$adb" exec-out screencap -p > zig-out/android-dex.png
# The places of the views: the column starts 160 px down, with a Button,
# a Switch, and the rows. uiautomator gives each view its bounds.
"$adb" shell uiautomator dump /sdcard/dex.xml > /dev/null
xml=$("$adb" shell cat /sdcard/dex.xml | tr -d '\r')
center() {
    echo "$xml" | tr '>' '\n' | grep "$1" | head -1 | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p' |
        awk '{print int(($1 + $3) / 2), int(($2 + $4) / 2)}'
}
# shellcheck disable=SC2046
"$adb" shell input tap $(center 'text="Tap me"')
# shellcheck disable=SC2046
"$adb" shell input tap $(center 'text="Wi-Fi"')
# shellcheck disable=SC2046
"$adb" shell input tap $(center 'text="Row 1"')
sleep 1
check "a click on the Button" "fire id 42 what 1 obj yes n 0"
check "a turn of the Switch" "fire id 43 what 3 obj yes n 1"
check "a click on a row" "fire id 45 what 11 obj yes n 1"
check "the SurfaceView gives its surface" "surface filled"
# The pixel in the middle of the SurfaceView has the color of dexprobe.c.
# Android 15 gives the SurfaceView the class android.view.View in the
# dump of uiautomator.
at=$(center 'class="android.view.SurfaceView"')
[ -n "$at" ] || at=$(center 'class="android.view.View"')
# shellcheck disable=SC2086
set -- $at
"$adb" exec-out screencap > "$work/screen.raw"
w=$(od -An -tu4 -N4 "$work/screen.raw" | tr -d ' ')
px=$(od -An -tx1 -j$((16 + ($2 * w + $1) * 4)) -N3 "$work/screen.raw" | tr -d ' ')
if [ "$px" = 1e4b8a ]; then echo "ok: native code draws in a SurfaceView among the views"; else echo "FAIL: the SurfaceView shows $px"; fail=1; fi
log | grep -E "FAIL|VerifyError|NoClassDefFound|ClassNotFound" | head -5 || true
"$adb" uninstall org.ztk.dexprobe > /dev/null
exit $fail
