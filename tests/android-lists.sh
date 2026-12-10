#!/bin/sh
# Bundles tests/android/lists.tcl into an APK, installs it on the running
# emulator or device, and checks the native lists of Android: a tap on a
# tk_optionMenu, on a read-only ttk::combobox, or on the arrow of an
# editable ttk::combobox shows a PopupMenu with a radio item for each
# value and the current value checked. A tap on an item sets the value
# and sends <<ComboboxSelected>>, and Back closes the list with no
# change. The screenshot of the open list goes to zig-out/android-lists.png.
#
#   tests/android-lists.sh [ztk] [target]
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
id=org.ztk.listtest
work=zig-out/android-lists
rm -rf "$work"
mkdir -p "$work"
"$ztk" bundle -o "$work/Lists.apk" --target "$target" --id $id tests/android/lists.tcl
"$adb" uninstall $id > /dev/null 2>&1 || true
"$adb" install "$work/Lists.apk" > /dev/null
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
wait_for 'ztk-test: e '
# A point of a widget in pixels of the screen: logical pixels times the
# density / 160. center gives its center, and arrow the middle of its
# right 12 logical pixels, where a combobox has its arrow.
density=$("$adb" shell wm density | tr -d '
' | sed -n 's/.*density: //p' | tail -1)
center() {
    set -- $(log | sed -n "s/.*ztk-test: $1 //p" | tail -1)
    echo $((($1 + $3 / 2) * density / 160)) $((($2 + $4 / 2) * density / 160))
}
arrow() {
    set -- $(log | sed -n "s/.*ztk-test: $1 //p" | tail -1)
    echo $((($1 + $3 - 12) * density / 160)) $((($2 + $4 / 2) * density / 160))
}
# Checks that the open list has the radio items $2... with $1 checked,
# or with no item checked when $1 is empty.
radios() {
    checked=$1
    shift
    sleep 1
    ui=$(dump)
    for t in "$@"; do
        echo "$ui" | grep -A2 "text=\"$t\"" | grep -q 'RadioButton' || fail "the list has no radio item $t"
    done
    if [ -n "$checked" ]; then
        echo "$ui" | grep -A2 "text=\"$checked\"" | grep -q 'RadioButton.*checked="true"' || fail "$checked is not checked"
    else
        if echo "$ui" | grep -q 'RadioButton.*checked="true"'; then fail "an item is checked"; fi
    fi
}

# tk_optionMenu: the value of the variable is checked.
"$adb" shell input tap $(center om)
radios Pears Apples Pears Plums
tap_text Plums
wait_for 'ztk-test: option Plums'

# A read-only combobox: a tap anywhere on it opens the list.
"$adb" shell input tap $(center c)
radios Red Red Green Blue
"$adb" exec-out screencap -p > zig-out/android-lists.png
tap_text Blue
wait_for 'ztk-test: combo Blue'

# Back closes the list with no change.
"$adb" shell input tap $(center c)
radios Blue Red Green Blue
"$adb" shell input keyevent KEYCODE_BACK
sleep 1
dump | grep -q 'text="Green"' && fail "Back did not close the list"
log | grep -q 'ztk-test: combo Green' && fail "Back changed the value"

# An editable combobox with an empty text: its arrow opens the list,
# with no item checked.
"$adb" shell input tap $(arrow e)
radios '' North South East West
tap_text West
wait_for 'ztk-test: edit West'

"$adb" uninstall $id > /dev/null
echo "ok: $target: a tk_optionMenu, a read-only combobox, and the arrow of an editable combobox open a PopupMenu of radio items with the current value checked; a tap sets the value; Back closes the list"
