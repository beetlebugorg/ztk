#!/bin/sh
# Checks the life of an Android app in the emulator with
# tests/android/life.tcl, one step for each item, and prints ok or FAIL
# for each:
#
#   home       Home and a return: AppBackground, AppForeground, the same process
#   back       Back and a launch: the same process and script, no second script
#   rotate     a turn of the display: a new size of the window
#   keyboard   a tap on the entry: the soft keyboard shows, and keys type text
#   font       a font scale of 1.3: the app reads it, with no new activity
#   dark       the night mode on and off: the app follows it
#   kill       Home and a kill of the process: the launch starts the script again
#   anr        no "Input dispatching timed out" and no crash in the whole run
#
#   tests/android-life.sh [-s SERIAL] [ztk] [target]
#
# The steps change settings of the system (font_scale, the night mode, the
# rotation), so the script runs only on an emulator (ro.kernel.qemu), and
# it puts each setting back. sh on macOS and Linux; Git Bash on Windows.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
serial=""
if [ "${1:-}" = -s ]; then serial=$2; shift 2; fi
ztk=${1:-zig-out/bin/ztk}
target=${2:-x86_64-linux-android}
pkg=org.ztk.life
act=$pkg/android.app.NativeActivity
out=zig-out/android-life
mkdir -p "$out"
adb() { if [ -n "$serial" ]; then "${ADB:-adb}" -s "$serial" "$@"; else "${ADB:-adb}" "$@"; fi; }
if [ "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" != 1 ] && [ "$(adb shell getprop ro.boot.qemu | tr -d '\r')" != 1 ]; then
    echo "SKIP: tests/android-life.sh changes settings of the system, so it runs only on an emulator"
    exit 77
fi
"$ztk" bundle -o "$out/life.apk" --target "$target" --id $pkg --name life tests/android/life.tcl
adb install -r "$out/life.apk" > /dev/null
restore() {
    adb shell settings put system font_scale 1.0
    adb shell cmd uimode night no > /dev/null
    adb shell settings put system accelerometer_rotation 1
}
trap restore EXIT
fail=0
log() { adb logcat -d -s ztk:I | tr -d '\r' | sed -n 's/.*life: //p'; }
pid() { adb shell pidof $pkg | tr -d '\r'; }
last() { log | grep "^tick" | tail -1; }
count() { log | grep "^tick" | tail -1 | sed 's/^tick n \([0-9]*\).*/\1/'; }
check() {
    if [ "$2" = 0 ]; then echo "ok: $1"; else echo "FAIL: $1: $3"; fail=1; fi
}
launch() { adb shell am start -W -n $act > /dev/null; sleep "${1:-3}"; }

adb shell am force-stop $pkg
adb logcat -b all -c
launch 4
p0=$(pid)

# Home and a return.
adb shell input keyevent KEYCODE_HOME
sleep 2
launch
r=1
log | grep -q '^event AppBackground' && log | grep -q '^event AppForeground' && [ "$(pid)" = "$p0" ] && r=0
check home $r "events: $(log | grep '^event' | tr '\n' ';') pid $(pid) was $p0"

# Back and a launch: the counter goes on, in one script.
n0=$(count)
adb logcat -b main -c
adb shell input keyevent KEYCODE_BACK
sleep 2
launch
sleep 2
n1=$(count)
ticks=$(log | grep -c '^tick n 1 ' || true)
r=1
[ "$(pid)" = "$p0" ] && [ "$n1" -gt "$n0" ] && [ "$ticks" = 0 ] && [ "$(log | grep '^tick' | awk '{print $3}' | sort | uniq -d | wc -l)" = 0 ] && r=0
check back $r "pid $(pid) was $p0, count $n0 then $n1, ticks with n 1: $ticks"

# A turn of the display.
s0=$(last | sed 's/.* size \([0-9x]*\) .*/\1/')
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 1
sleep 3
s1=$(last | sed 's/.* size \([0-9x]*\) .*/\1/')
adb shell settings put system user_rotation 0
sleep 3
r=1
[ "$s0" != "$s1" ] && [ "${s0%x*}" = "${s1#*x}" ] && r=0
check rotate $r "size $s0, turned $s1"

# The soft keyboard: a tap on the entry, then keys.
adb exec-out screencap -p > "$out/life.png"
eb=$(log | grep -c . || true)
adb shell input tap "$(adb shell wm size | tr -d '\r' | sed -n 's/.*size: \([0-9]*\)x.*/\1/p' | tail -1 | awk '{print int($1 / 2)}')" "$(adb shell wm density | tr -d '\r' | sed -n 's/.*density: //p' | tail -1 | awk '{print int(100 * $1 / 160)}')"
sleep 2
shown=$(adb shell dumpsys input_method | tr -d '\r' | grep -o 'mInputShown=[a-z]*' | head -1)
adb shell input text hi
sleep 2
r=1
[ "$shown" = mInputShown=true ] && last | grep -q 'entry {hi}' && r=0
check keyboard $r "$shown, $(last | grep -o 'entry.*')"
adb exec-out screencap -p > "$out/keyboard.png"
adb shell input keyevent KEYCODE_BACK
sleep 1

# The font scale.
n0=$(count)
adb logcat -b main -c
adb shell settings put system font_scale 1.3
sleep 3
r=1
adb logcat -d -s ztk:I | grep -q 'font scale 1.30' && [ "$(pid)" = "$p0" ] && [ "$(count)" -gt "$n0" ] && r=0
check font $r "config: $(adb logcat -d -s ztk:I | tr -d '\r' | grep 'config:' | tail -1 | sed 's/.*config: //')"
adb shell settings put system font_scale 1.0
sleep 2

# The night mode.
bg0=$(last | sed 's/.* bg \([^ ]*\) .*/\1/')
adb shell cmd uimode night yes > /dev/null
sleep 3
bg1=$(last | sed 's/.* bg \([^ ]*\) .*/\1/')
adb exec-out screencap -p > "$out/dark.png"
adb shell cmd uimode night no > /dev/null
sleep 3
bg2=$(last | sed 's/.* bg \([^ ]*\) .*/\1/')
r=1
[ "$bg0" != "$bg1" ] && [ "$bg0" = "$bg2" ] && r=0
check dark $r "background $bg0, dark $bg1, light $bg2"

# Home, a kill of the process, and a launch: the script starts again.
adb shell input keyevent KEYCODE_HOME
sleep 2
adb shell am kill $pkg
sleep 2
gone=$(pid)
adb logcat -b main -c
launch 4
r=1
[ -z "$gone" ] && [ -n "$(pid)" ] && [ "$(pid)" != "$p0" ] && log | grep -q '^tick n 1 ' && r=0
check kill $r "pid after the kill: ${gone:-none}, after the launch: $(pid)"

# No ANR and no crash in the run.
anr=$(adb logcat -b all -d | tr -d '\r' | grep -c -E "Input dispatching timed out.*$pkg|ANR in $pkg|Fatal signal.*$pkg" || true)
check anr "$anr" "$anr lines of an ANR or a crash"
adb uninstall $pkg > /dev/null
exit $fail
