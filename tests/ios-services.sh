#!/bin/sh
# Tests the clipboard of iOS and ztcl::open on iOS in the iOS Simulator:
# the app puts text on the clipboard, which the pasteboard of the
# Simulator must then have (simctl pbpaste), and opens a URL, which starts
# Safari. It needs Xcode.
# Usage: tests/ios-services.sh [simulator name or UDID]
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
app=zig-out/ios-sim/ZtkServices.app
rm -rf "$app"
# The text of this run, so that the text of an earlier run on the
# pasteboard cannot pass the check.
token="from ztk $$"
sed "s/from ztk/$token/" tests/ios/services.tcl >zig-out/ios-sim/services.tcl
zig-out/bin/ztk bundle -o "$app" --allow launch,file,channels --target "$target" --id org.ztk.services zig-out/ios-sim/services.tcl
want=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-services.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/services.txt
xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.services >"$log" 2>&1 &
pid=$!
n=0
until grep -q "services: done" "$log" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 60 ]; then
        echo "ios-services.sh: the app did not end; the output:" >&2
        cat "$log" >&2
        kill "$pid" 2>/dev/null || true
        exit 1
    fi
    sleep 1
done
# The pasteboard of the Simulator gets the text a moment later.
sleep 2
paste=$(xcrun simctl pbpaste "$udid")
xcrun simctl terminate "$udid" org.ztk.services 2>/dev/null || true
xcrun simctl terminate "$udid" com.apple.mobilesafari 2>/dev/null || true
kill "$pid" 2>/dev/null || true
xcrun simctl uninstall "$udid" org.ztk.services
fail=0
# check NAME WANT: the line "services: NAME" of the log is "services: NAME WANT".
check() {
    got=$(tr -d '\r' <"$log" | sed -n "s/^services: $1 *//p" | head -1)
    if [ "$got" = "$2" ]; then echo "ok $1"; else echo "FAIL $1: got \"$got\", want \"$2\""; fail=1; fi
}
check own "$token"
check open-file 1
check open-scheme '1 ztcl::open does not open URLs with the scheme "ftp"'
check open-url 0
if [ "$paste" = "$token" ]; then echo "ok pasteboard"; else echo "FAIL pasteboard: got \"$paste\""; fail=1; fi
[ "$fail" -eq 0 ] && echo "ios-services.sh: passed"
exit "$fail"
