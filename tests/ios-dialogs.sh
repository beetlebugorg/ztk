#!/bin/sh
# Tests the native dialogs of tk_messageBox, tk_chooseColor, and
# tk_getOpenFile on iOS
# (src/platform/ios/dialogs.zig) in the iOS Simulator. A script waits for
# each dialog, so ZTK_TEST_MODAL gives the answer of each one after a
# second; the test runs tests/ios/dialogs.tcl with five answers and
# checks each result. It needs Xcode.
# Usage: tests/ios-dialogs.sh [simulator name or UDID]
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
case "$(uname -m)" in
arm64) target=aarch64-ios-simulator ;;
*) target=x86_64-ios-simulator ;;
esac
zig build ${ZTK_FORK:+--fork="$ZTK_FORK"}
zig build runtimes -Druntime-targets="$target" ${ZTK_FORK:+--fork="$ZTK_FORK"}
mkdir -p zig-out/ios-sim
app=zig-out/ios-sim/ZtkDialogs.app
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.dialogs tests/ios/dialogs.tcl
want=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-dialogs.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/dialogs.txt
fail=0
# run ANSWER: runs the app with the answer ANSWER for each dialog.
run() {
    SIMCTL_CHILD_ZTK_TEST_MODAL="$1" xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.dialogs >"$log" 2>&1 &
    pid=$!
    n=0
    until grep -q "dialogs: done" "$log" 2>/dev/null; do
        n=$((n + 1))
        if [ "$n" -gt 60 ]; then
            echo "ios-dialogs.sh: the app did not end its dialogs; the output:" >&2
            cat "$log" >&2
            kill "$pid" 2>/dev/null || true
            exit 1
        fi
        sleep 1
    done
    xcrun simctl terminate "$udid" org.ztk.dialogs 2>/dev/null || true
    kill "$pid" 2>/dev/null || true
}
# check NAME WANT: the line "dialogs: NAME" of the log is "dialogs: NAME WANT".
check() {
    got=$(tr -d '\r' <"$log" | sed -n "s/^dialogs: $1 *//p" | head -1)
    if [ "$got" = "$2" ]; then echo "ok $answer $1"; else echo "FAIL $answer $1: got \"$got\", want \"$2\""; fail=1; fi
}
answer=no
run "$answer"
check native "1 1"
check yesno no
check okcancel ""
check abortretryignore ""
check color ""
check event fired
answer=cancel
run "$answer"
check yesno ""
check okcancel cancel
answer=retry
run "$answer"
check abortretryignore retry
check kinds "1 1 1"
check open none
check multiple "0 "
answer="pick-me.txt,note.md"
run "$answer"
check open "1 a list"
check multiple "2 pick-me.txt note.md"
answer="#22c55e"
run "$answer"
check color "#22c55e"
check yesno ""
xcrun simctl uninstall "$udid" org.ztk.dialogs
[ "$fail" -eq 0 ] && echo "ios-dialogs.sh: passed"
exit "$fail"
