#!/bin/sh
# Checks the coordinates of touch on Android under the zoom and a
# rotation: tests/android/canvas.tcl draws a target and logs it; this
# script taps its center and drags on it with `adb shell input`, in
# pixels of the screen (logical pixels times the zoom times the density /
# 160), and checks that the canvas got <ButtonPress-1>, <B1-Motion>,
# <ButtonRelease-1>, and <<TouchBegan>>, <<TouchMoved>>, <<TouchEnded>>
# at points inside the target. It runs at a zoom of 1 in portrait, at
# 1.5 in landscape, and at 1 in portrait again.
#
#   tests/android-touch.sh [-s SERIAL] [ztk] [target]
#
# It needs the runtime of the target next to the ztk program. sh on
# macOS and Linux; Git Bash on Windows.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
serial=""
if [ "${1:-}" = -s ]; then serial=$2; shift 2; fi
ztk=${1:-zig-out/bin/ztk}
target=${2:-x86_64-linux-android}
pkg=org.ztk.touchtest
out=zig-out/android-touch
mkdir -p "$out"
adb() { if [ -n "$serial" ]; then "${ADB:-adb}" -s "$serial" "$@"; else "${ADB:-adb}" "$@"; fi; }
"$ztk" bundle -o "$out/TouchTest.apk" --target "$target" --id $pkg tests/android/canvas.tcl
adb install -r "$out/TouchTest.apk" > /dev/null
adb logcat -c
adb shell am start -W -n $pkg/android.app.NativeActivity > /dev/null
density=$(adb shell wm density | tr -d '\r' | sed -n 's/.*density: //p' | tail -1)
log() { adb logcat -d -s ztk:I | tr -d '\r' | sed -n 's/.*touch-test: //p'; }
fail=0
# Waits for the line of the target with zoom Z and an orientation
# (portrait or landscape), and sets the target in pixels of the screen.
target_of() {
    n=0
    while :; do
        line=$(log | grep "^target $1 " | tail -1)
        if [ -n "$line" ]; then
            set -- $line "$2"
            if { [ "$8" = landscape ] && [ "$3" -gt "$4" ]; } || { [ "$8" = portrait ] && [ "$3" -lt "$4" ]; }; then
                tx=$5 ty=$6 ts=$7
                scale=$(awk -v z="$2" -v d="$density" 'BEGIN { print z * d / 160 }')
                return
            fi
        fi
        n=$((n + 1))
        [ $n -lt 60 ] || { echo "FAIL: no target at zoom $1 in $2"; log | tail -3; exit 1; }
        sleep 0.25
    done
}
px() { awk -v v="$1" -v s="$scale" 'BEGIN { printf "%d", v * s }'; }
# The last event NAME is inside the target (logical pixels of the canvas).
inside() {
    name=$1
    set -- $(log | grep "^$name " | tail -1)
    # press X Y, or TouchBegan FINGER X Y.
    case $# in
    3) x=$2 y=$3 ;;
    4) x=$3 y=$4 ;;
    *) echo "no $name"; return 1 ;;
    esac
    awk -v x="$x" -v y="$y" -v tx="$tx" -v ty="$ty" -v ts="$ts" 'BEGIN { exit !(x >= tx && x <= tx + ts && y >= ty && y <= ty + ts) }' || { echo "$name at $x $y, the target is $tx $ty $ts"; return 1; }
}
step() {
    target_of "$1" "$2"
    cx=$(px "$((tx + ts / 2))")
    cy=$(px "$((ty + ts / 2))")
    adb logcat -c
    adb shell input tap "$cx" "$cy"
    sleep 0.5
    # A drag inside the target: from a quarter to three quarters of it.
    x0=$(px "$((tx + ts / 4))"); y0=$(px "$((ty + ts / 4))")
    x1=$(px "$((tx + ts * 3 / 4))"); y1=$(px "$((ty + ts * 3 / 4))")
    adb shell input swipe "$x0" "$y0" "$x1" "$y1" 400
    sleep 0.5
    bad=""
    for e in press motion release TouchBegan TouchMoved TouchEnded; do
        r=$(inside $e) || bad="$bad; $r"
    done
    if [ -z "$bad" ]; then
        echo "ok: zoom $1, $2: tap and drag inside the target ($tx $ty $ts at scale $scale)"
    else
        echo "FAIL: zoom $1, $2$bad"
        fail=1
    fi
}
n=0
until log | grep -q "^appdata "; do n=$((n + 1)); [ $n -lt 40 ] || break; sleep 0.25; done
appdata=$(log | sed -n "s/^appdata //p" | tail -1)
if [ "$appdata" = saved ]; then echo "ok: tk appdata takes a write and a read"; else echo "FAIL: tk appdata: $appdata"; fail=1; fi
step 1.0 portrait
adb shell input keyevent KEYCODE_N
step 1.5 landscape
adb shell input keyevent KEYCODE_N
step 1.0 portrait
adb exec-out screencap -p > "$out/touch.png"
adb uninstall $pkg > /dev/null
exit $fail
