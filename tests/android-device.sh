#!/bin/sh
# Installs an APK on an Android emulator or device, starts it, runs a
# list of actions with `adb shell input`, takes screenshots, keeps the
# log of the app only, and uninstalls the app. It touches no other app,
# data, or setting of the device. sh on macOS and Linux; Git Bash on
# Windows (the sh of Git for Windows).
#
#   tests/android-device.sh [-s SERIAL] [-o DIR] [--keep] APK PACKAGE [ACTION ...]
#
# The actions, in order:
#
#   shot NAME        a screenshot DIR/NAME.png
#   wait MS          a wait
#   tap X Y          a tap at a point of the screen, in pixels
#   tap BUTTON       a tap on a touch button of a game of the Toys page:
#                    left, right, up, down, a, b, or start
#   hold BUTTON MS   a press of that button for MS milliseconds
#   key NAME         a key, such as KEYCODE_DPAD_RIGHT
#
# The buttons come from the line `toyhost: zoom Z X Y W H ...` that the
# host of the games (docs/toys/native/toyhost.tcl) writes to the log, in
# logical pixels, times the density of the screen / 160.
#
# It prints the Android version, the ABI, the size and the density of
# the screen, the renderer that ztk logged, and whether the app ran to
# the end with no crash and no ANR. The serial of the device goes to no
# file. ADB names the adb program (default: adb on the PATH).
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
serial=""
out="zig-out/android-device"
keep=0
while [ $# -gt 0 ]; do
    case $1 in
    -s) serial=$2; shift 2 ;;
    -o) out=$2; shift 2 ;;
    --keep) keep=1; shift ;;
    *) break ;;
    esac
done
[ $# -ge 2 ] || { echo "usage: tests/android-device.sh [-s SERIAL] [-o DIR] [--keep] APK PACKAGE [ACTION ...]"; exit 2; }
apk=$1
pkg=$2
shift 2
adb() { if [ -n "$serial" ]; then "${ADB:-adb}" -s "$serial" "$@"; else "${ADB:-adb}" "$@"; fi; }
mkdir -p "$out"
# The device.
version=$(adb shell getprop ro.build.version.release | tr -d '\r')
abi=$(adb shell getprop ro.product.cpu.abi | tr -d '\r')
size=$(adb shell wm size | tr -d '\r' | sed -n 's/.*size: //p' | tail -1)
density=$(adb shell wm density | tr -d '\r' | sed -n 's/.*density: //p' | tail -1)
echo "device: Android $version, $abi, $size, density $density"
adb install -r "$apk" > /dev/null
adb logcat -c
adb shell am start -W -n "$pkg/android.app.NativeActivity" > /dev/null
pid=""
n=0
while [ -z "$pid" ] && [ $n -lt 40 ]; do
    pid=$(adb shell pidof "$pkg" | tr -d '\r' || true)
    [ -n "$pid" ] || sleep 0.25
    n=$((n + 1))
done
[ -n "$pid" ] || { echo "FAIL: $pkg did not start"; exit 1; }
applog() { adb logcat -d --pid="$pid" | tr -d '\r'; }
# The touch buttons of the game, in pixels of the screen.
boxes=""
buttons() {
    [ -n "$boxes" ] && return
    n=0
    until applog | grep -q 'toyhost: zoom'; do
        n=$((n + 1))
        [ $n -lt 80 ] || { echo "FAIL: no line of the host in the log"; exit 1; }
        sleep 0.25
    done
    boxes=$(applog | sed -n 's/.*toyhost: zoom //p' | tail -1)
}
# The point of BUTTON: a fraction of the box of its touch button.
point() {
    buttons
    set -- $boxes "$1"
    z=$1
    case ${14} in
    left) bx=$2 by=$3 bw=$4 bh=$5 fx=20 fy=50 ;;
    right) bx=$2 by=$3 bw=$4 bh=$5 fx=80 fy=50 ;;
    up) bx=$2 by=$3 bw=$4 bh=$5 fx=50 fy=20 ;;
    down) bx=$2 by=$3 bw=$4 bh=$5 fx=50 fy=80 ;;
    a) bx=$6 by=$7 bw=$8 bh=$9 fx=75 fy=36 ;;
    b) bx=$6 by=$7 bw=$8 bh=$9 fx=25 fy=64 ;;
    start) bx=${10} by=${11} bw=${12} bh=${13} fx=50 fy=50 ;;
    *) echo "FAIL: no button ${14}"; exit 1 ;;
    esac
    awk -v z="$z" -v d="$density" -v x="$bx" -v y="$by" -v w="$bw" -v h="$bh" -v fx="$fx" -v fy="$fy" \
        'BEGIN { s = z * d / 160; printf "%d %d", (x + w * fx / 100) * s, (y + h * fy / 100) * s }'
}
while [ $# -gt 0 ]; do
    case $1 in
    shot) adb exec-out screencap -p > "$out/$2.png"; echo "shot: $out/$2.png"; shift 2 ;;
    wait) sleep "$(awk -v ms="$2" 'BEGIN { print ms / 1000 }')"; shift 2 ;;
    tap)
        if [ $# -ge 3 ] && [ "$2" -eq "$2" ] 2> /dev/null; then
            adb shell input tap "$2" "$3"
            shift 3
        else
            adb shell input tap $(point "$2")
            shift 2
        fi
        ;;
    hold)
        p=$(point "$2")
        adb shell input swipe $p $p "$3"
        shift 3
        ;;
    key) adb shell input keyevent "$2"; shift 2 ;;
    *) echo "FAIL: unknown action $1"; exit 2 ;;
    esac
done
alive=$(adb shell pidof "$pkg" | tr -d '\r' || true)
applog > "$out/$pkg.log"
renderer=$(sed -n 's/.*: renderer //p' "$out/$pkg.log" | tail -1)
echo "renderer: ${renderer:-not logged}"
anr=$(adb logcat -d | tr -d '\r' | grep -c "ANR in $pkg" || true)
crash=$(grep -c -E 'FATAL|Fatal signal' "$out/$pkg.log" || true)
[ "$keep" = 1 ] || adb uninstall "$pkg" > /dev/null
if [ -n "$alive" ] && [ "$anr" = 0 ] && [ "$crash" = 0 ]; then
    echo "ok: $pkg ran to the end with no crash and no ANR; log: $out/$pkg.log"
else
    echo "FAIL: $pkg: alive=${alive:+yes} ANR=$anr crash=$crash; log: $out/$pkg.log"
    exit 1
fi
