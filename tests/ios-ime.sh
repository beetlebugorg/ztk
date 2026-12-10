#!/bin/sh
# Checks the text input of the soft keyboard of iOS (ztk#1538) in the
# Simulator, in an entry and in a text widget: typed text, a replace of
# autocorrect, a new line, and the marked text of an input method with its
# commit. ZTK_TEST_TEXT calls the methods of UITextInput that the keyboard
# calls (src/platform/ios/uikit.zig): simctl has no command for a touch
# on the keys. After each edit `<CARET>` prints the rectangle that UIKit
# gets from firstRectForRange:, where the keyboard shows the candidates;
# it must be the insert cursor of the widget, from its `bbox insert`. It
# needs Xcode.
# Usage: tests/ios-ime.sh [simulator name]
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")/.."
: "${DEVELOPER_DIR:=/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR
case "$(uname -m)" in
arm64) target=aarch64-ios-simulator ;;
*) target=x86_64-ios-simulator ;;
esac
zig build ${ZTK_FORK:+--fork="$ZTK_FORK"}
zig build runtimes -Druntime-targets="$target" ${ZTK_FORK:+--fork="$ZTK_FORK"}
out=zig-out/ios-ime
app=$out/Ime.app
rm -rf "$app"
mkdir -p "$out"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.imetest --name Ime tests/ios/ime.tcl
name=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$name (" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-ime.sh: no simulator \"$name\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
fail=0

# run NAME TAP TEXT WANT: taps the widget, sends TEXT, and checks that the
# last line of the app is WANT, and that the last rectangle of UIKit is
# the cursor of that line.
run() {
    step=$1
    log=$out/$1.txt
    SIMCTL_CHILD_ZTK_TEST_TAPS="$2" SIMCTL_CHILD_ZTK_TEST_TEXT="$3" xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.imetest >"$log" 2>&1 &
    pid=$!
    n=0
    until tr -d '\r' <"$log" | grep -aq "ztk: test caret"; do
        n=$((n + 1))
        if [ $n -gt 60 ]; then echo "FAIL: $1: no caret line"; fail=1; kill $pid 2>/dev/null; return; fi
        sleep 0.5
    done
    sleep 1.5
    kill $pid 2>/dev/null || true
    last=$(tr -d '\r' <"$log" | grep -a '^ime: ' | tail -1 | sed 's/^ime: //')
    caret=$(tr -d '\r' <"$log" | grep -a 'ztk: test caret' | tail -1 | sed 's/.*test caret //')
    state=${last% caret *}
    if [ "$state" = "$4" ]; then printf 'ok: %s (%s)\n' "$step" "$state"; else printf 'FAIL: %s: %s, want %s\n' "$step" "$state" "$4"; fail=1; fi
    # The cursor of the widget, x y h, against x y w h of UIKit.
    set -- ${last##* caret }
    want="$1 $2 2 $3"
    if [ "$caret" = "$want" ]; then echo "ok: $step caret ($caret)"; else echo "FAIL: $step caret: $caret, want $want"; fail=1; fi
}

run entry "200,100" "helo|<REPLACE:0:4:hello>| |<MARK:k>|<MARK:か>|<MARK:かな>|<UNMARK>|<CARET>" "entry {hello かな} cursor 8"
run text "200,190" "ab|<NL>|cd|<REPLACE:3:5:CD>|<MARK:か>|<UNMARK>|<CARET>" "text {ab\\nCDか} cursor 2.3"
xcrun simctl terminate "$udid" org.ztk.imetest 2>/dev/null || true
exit $fail
