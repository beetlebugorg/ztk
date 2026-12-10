#!/bin/sh
# Bundles tests/android/menus.tcl into an APK, installs it on the running
# emulator or device, and checks the native menus of Android: a tap on a
# menu button shows a PopupMenu with the entries of the Tk menu, a check
# entry, a group of radio entries with the value of the variable checked,
# a cascade, and a disabled entry. A tap on an item runs its command, the
# cascade runs its -postcommand and shows its submenu, a tap on the
# disabled entry runs no command, and Back closes the menu. A tap on the
# drawn menu bar opens its cascade as a PopupMenu. The screenshot of the
# open menu goes to zig-out/android-menus.png.
#
#   tests/android-menus.sh [ztk] [target]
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
id=org.ztk.menutest
work=zig-out/android-menus
rm -rf "$work"
mkdir -p "$work"
"$ztk" bundle -o "$work/Menus.apk" --target "$target" --id $id tests/android/menus.tcl
"$adb" uninstall $id > /dev/null 2>&1 || true
"$adb" install "$work/Menus.apk" > /dev/null
"$adb" logcat -c
"$adb" shell am start -W -n $id/android.app.NativeActivity > /dev/null
log() { "$adb" logcat -d -s ztk:I | tr -d '\r'; }
fail() {
    echo "FAIL: $1"
    log
    exit 1
}
wait_for() {
    n=0
    until log | grep -q "$1"; do
        n=$((n + 1))
        [ $n -lt 40 ] || fail "no \"$1\" in the log"
        sleep 0.5
    done
}
# The views on the screen, one node on each line.
dump() {
    "$adb" shell uiautomator dump /data/local/tmp/ztk-ui.xml > /dev/null
    "$adb" shell cat /data/local/tmp/ztk-ui.xml | tr '<' '\n'
}
# Waits for the view with the text $1 and taps its center.
tap_text() {
    n=0
    while :; do
        b=$(dump | grep "text=\"$1\"" | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p' | head -1)
        [ -n "$b" ] && break
        n=$((n + 1))
        [ $n -lt 10 ] || fail "no view with the text \"$1\""
        sleep 0.5
    done
    set -- $b
    "$adb" shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2))
}
wait_for 'ztk-test: button'
# The center of a widget in pixels of the screen: logical pixels times
# the density / 160.
density=$("$adb" shell wm density | tr -d '\r' | sed -n 's/.*density: //p' | tail -1)
center() {
    set -- $(log | sed -n "s/.*ztk-test: $1 //p" | tail -1)
    echo $((($1 + $3 / 2) * density / 160)) $((($2 + $4 / 2) * density / 160))
}
# The menu of the button: each entry, the check box, and the radio group.
"$adb" shell input tap $(center button)
wait_for 'ztk-test: post'
sleep 1
ui=$(dump)
for t in Open Bold Small Large More Off; do
    echo "$ui" | grep -q "text=\"$t\"" || fail "the menu has no item $t"
done
echo "$ui" | grep -A2 'text="Small"' | grep -q 'RadioButton.*checked="true"' || fail "Small is not checked"
echo "$ui" | grep -A2 'text="Large"' | grep -q 'RadioButton.*checked="false"' || fail "Large is checked"
echo "$ui" | grep -A2 'text="Bold"' | grep -q 'CheckBox' || fail "Bold has no check box"
echo "$ui" | grep -B3 'text="Off"' | grep -q 'enabled="false"' || fail "Off is enabled"
"$adb" exec-out screencap -p > zig-out/android-menus.png
tap_text Large
wait_for 'ztk-test: size large'

# A check entry.
"$adb" shell input tap $(center button)
tap_text Bold
wait_for 'ztk-test: bold 1'

# The disabled entry runs no command, and Back closes the menu.
"$adb" shell input tap $(center button)
tap_text Off
sleep 1
log | grep -q 'ztk-test: off' && fail "the disabled entry ran its command"
"$adb" shell input keyevent KEYCODE_BACK
sleep 1
dump | grep -q 'text="Open"' && fail "Back did not close the menu"

# The cascade: its -postcommand, then its submenu.
"$adb" shell input tap $(center button)
tap_text More
wait_for 'ztk-test: more'
tap_text Deep
wait_for 'ztk-test: deep'

# The drawn menu bar opens its cascade as a native menu. The point is
# below the status bar (ztk#726).
wait_for 'ztk-test: bar'
"$adb" shell input tap $(center bar)
tap_text Quit
wait_for 'ztk-test: quit'

"$adb" uninstall $id > /dev/null
echo "ok: $target: the PopupMenu of a menu button has the entries, the check box, the radio group, and a disabled entry; a tap runs an item, a check, a radio, and a cascade; Back closes it; the menu bar opens its cascade"
