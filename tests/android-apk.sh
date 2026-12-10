#!/bin/sh
# Bundles tests/android/fill.c into an APK with `ztk bundle -o Name.apk`,
# installs it on the running emulator or device with adb, starts it, and
# checks that the window shows the color of fill.c and that the app read
# its assets/ztk.conf. It needs ANDROID_NDK_HOME (NDK r28c or later) and
# adb on the PATH, or ADB.
#
#   tests/android-apk.sh [ztk] [target]
#
# The target is x86_64-linux-android (default, for the emulator on an
# x86-64 host) or aarch64-linux-android. The screenshot goes to
# zig-out/android-apk.png.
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
work=zig-out/android-apk
rm -rf "$work"
mkdir -p "$work/app"
echo 'puts hello' > "$work/app/main.tcl"
"$clang" --target=$clang_target -O1 -Wall -shared -fPIC -Wl,-z,max-page-size=16384 \
    tests/android/fill.c -o "$work/libfill.so" -landroid -llog
"$ztk" bundle -o "$work/ApkTest.apk" --target "$target" --runner "$work/libfill.so" \
    --id org.ztk.apktest "$work/app/main.tcl"
"$adb" uninstall org.ztk.apktest > /dev/null 2>&1 || true
"$adb" install "$work/ApkTest.apk"
"$adb" logcat -c
"$adb" shell am start -W -n org.ztk.apktest/android.app.NativeActivity
# Wait for the first frame, up to 20 seconds.
n=0
until "$adb" logcat -d -s ztk-apk-test:I | grep -q filled; do
    n=$((n + 1))
    [ $n -lt 40 ] || { echo "FAIL: no frame"; "$adb" logcat -d -s ztk-apk-test; exit 1; }
    sleep 0.5
done
"$adb" logcat -d -s ztk-apk-test:I | grep -q 'conf: main=main.tcl' || { echo "FAIL: no assets/ztk.conf"; exit 1; }
"$adb" exec-out screencap -p > zig-out/android-apk.png
# The raw form: width, height, format, color space (u32 each), then RGBA rows.
"$adb" exec-out screencap > "$work/screen.raw"
w=$(od -An -tu4 -N4 "$work/screen.raw" | tr -d ' ')
h=$(od -An -tu4 -j4 -N4 "$work/screen.raw" | tr -d ' ')
px=$(od -An -tx1 -j$((16 + ((h / 2) * w + w / 2) * 4)) -N3 "$work/screen.raw" | tr -d ' ')
[ "$px" = 1e4b8a ] || { echo "FAIL: the pixel in the middle of the screen is $px; fill.c gives 1e4b8a"; exit 1; }
echo "ok: $target, the window has the color of fill.c (${w}x$h), and the app read assets/ztk.conf"
