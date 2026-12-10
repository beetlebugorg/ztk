#!/bin/sh
# Bundles tests/android/app.tcl with the ztk runtime of Android into an
# APK, installs it on the running emulator or device, and checks the
# runtime: the main script runs, a tap on its button runs the command of
# the button, a tap on the entry gives it the focus, the app gets its
# insets, and Home and a return give <<AppBackground>> and
# <<AppForeground>>. The screenshot goes to zig-out/android-app.png.
#
#   tests/android-app.sh [ztk] [target]
#
# It needs the runtime of the target (`zig build android -Dtarget=...`)
# next to the ztk program, and adb on the PATH, or ADB.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
ztk=${1:-zig-out/bin/ztk}
target=${2:-x86_64-linux-android}
adb=${ADB:-adb}
id=org.ztk.apptest
work=zig-out/android-app
rm -rf "$work"
mkdir -p "$work"
"$ztk" bundle -o "$work/AppTest.apk" --target "$target" --id $id tests/android/app.tcl
"$adb" uninstall $id > /dev/null 2>&1 || true
"$adb" install "$work/AppTest.apk"
"$adb" logcat -c
"$adb" shell am start -W -n $id/android.app.NativeActivity > /dev/null
log() { "$adb" logcat -d -s ztk:I | tr -d '\r'; }
wait_for() {
    n=0
    until log | grep -q "$1"; do
        n=$((n + 1))
        [ $n -lt 40 ] || { echo "FAIL: no \"$1\" in the log"; log; exit 1; }
        sleep 0.5
    done
}
wait_for 'ztk-test: button'
wait_for 'ztk-test: insets'
# The center of a widget in pixels of the screen: logical pixels times
# the density / 160.
density=$("$adb" shell wm density | tr -d '\r' | sed -n 's/.*density: //p' | tail -1)
center() {
    set -- $(log | sed -n "s/.*ztk-test: $1 //p" | tail -1)
    echo $((($1 + $3 / 2) * density / 160)) $((($2 + $4 / 2) * density / 160))
}
"$adb" shell input tap $(center button)
wait_for 'ztk-test: tapped'
"$adb" shell input tap $(center entry)
wait_for 'ztk-test: focus .e'
"$adb" exec-out screencap -p > zig-out/android-app.png
"$adb" shell input keyevent KEYCODE_HOME
wait_for 'ztk-test: background'
"$adb" shell am start -n $id/android.app.NativeActivity > /dev/null
wait_for 'ztk-test: foreground'
echo "ok: $target: the script ran, a tap ran the button, a tap focused the entry, $(log | sed -n 's/.*ztk-test: \(insets .*\)/\1/p' | tail -1), and Home gave background and foreground"
