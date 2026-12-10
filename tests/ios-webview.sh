#!/bin/sh
# Runs the contract of ztk::webview (tests/webview/contract.tcl) and the
# checks of its input (tests/webview/input.tcl) in the iOS Simulator, on
# the engine of WKWebView (src/webview/wk.zig). Each script is an app of
# ztk bundle with the grant webview; the script prints one line for each
# check and a last line with the counts. It needs Xcode.
# Usage: tests/ios-webview.sh [simulator name]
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
out=zig-out/ios-webview
mkdir -p "$out"
name=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$name (" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-webview.sh: no simulator \"$name\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
fail=0

# run NAME SCRIPT LAST: makes and starts the app of SCRIPT, and waits
# for its line of counts, which starts with LAST.
run() {
    app=$out/$1.app
    id=org.ztk.webview$1
    rm -rf "$app"
    zig-out/bin/ztk bundle -o "$app" --target "$target" --id "$id" --name "Webview$1" --allow webview "$2"
    xcrun simctl install "$udid" "$app"
    log=$out/$1.txt
    xcrun simctl launch --console-pty --terminate-running-process "$udid" "$id" >"$log" 2>&1 &
    pid=$!
    n=0
    until tr -d '\r' <"$log" | grep -aq "^$3"; do
        n=$((n + 1))
        if [ $n -gt 240 ]; then
            echo "FAIL: $1: no line of counts; its output:"
            tr -d '\r' <"$log" | tail -20
            fail=1
            kill $pid 2>/dev/null || true
            return
        fi
        sleep 0.5
    done
    kill $pid 2>/dev/null || true
    xcrun simctl terminate "$udid" "$id" 2>/dev/null || true
    tr -d '\r' <"$log" | grep -a -E '^(ok|FAIL|engine:)' || true
    counts=$(tr -d '\r' <"$log" | grep -a "^$3" | tail -1)
    echo "$counts"
    case "$counts" in *" 0 fail") ;; *) fail=1 ;; esac
}

run contract tests/webview/contract.tcl "webview contract:"
run input tests/webview/input.tcl "webview input:"

# keys NAME TAPS TEXT WANT: starts the app of tests/ios/webview-keys.tcl
# with ZTK_TEST_TAPS and ZTK_TEST_TEXT, and checks the lines of the
# responder and the last value of the field: WANT.
app=$out/keys.app
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.webviewkeys --name WebviewKeys --allow webview tests/ios/webview-keys.tcl
xcrun simctl install "$udid" "$app"
keys() {
    log=$out/keys-$1.txt
    SIMCTL_CHILD_ZTK_TEST_TAPS="$2" SIMCTL_CHILD_ZTK_TEST_TEXT="$3" xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.webviewkeys >"$log" 2>&1 &
    pid=$!
    sleep 12
    kill $pid 2>/dev/null || true
    xcrun simctl terminate "$udid" org.ztk.webviewkeys 2>/dev/null || true
    got="$(tr -d '\r' <"$log" | grep -a 'ztk: test responder' | sed 's/.*responder //' | tr '\n' ' ')value $(tr -d '\r' <"$log" | grep -a '^webview keys: value' | tail -1 | sed 's/^webview keys: value *//')"
    if [ "$got" = "$4" ]; then echo "ok   keyboard: $1"; else echo "FAIL keyboard: $1: got {$got}, want {$4}"; fail=1; fi
}
# A tap on the field shows the keyboard, and its text goes in.
keys field "@4000 50,25" "<RESPONDER>|hi|<BS>|X|<RESPONDER>" "1 1 value hX"
# A tap on the page outside the field hides it.
keys outside "@4000 50,25 @1000 160,150" "<RESPONDER>" "0 value "
[ $fail = 0 ] && echo "PASS: ztk::webview on iOS" || echo "FAIL: ztk::webview on iOS"
exit $fail
