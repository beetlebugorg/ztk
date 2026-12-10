#!/bin/sh
# Tests the iOS app through changes of the system in the iOS Simulator:
# the rotation, the safe areas, the dark mode, the size of text of
# Dynamic Type, the background and the foreground, and a memory warning.
# At the end the app must still run: the system did not stop it. It
# needs Xcode, and it puts the appearance and the size of text of the
# simulator back to light and large.
# Usage: tests/ios-robust.sh [simulator name or UDID]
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
app=zig-out/ios-sim/ZtkRobust.app
rm -rf "$app"
zig-out/bin/ztk bundle -o "$app" --target "$target" --id org.ztk.robust tests/ios/robust.tcl
want=${1:-$(xcrun simctl list devices available | sed -n 's/^ *\(iPhone[^(]*\) (.*/\1/p' | head -1 | sed 's/ *$//')}
udid=$(xcrun simctl list devices available | grep -F "$want" | head -1 | sed 's/.*(\([0-9A-F-]*\)).*/\1/')
[ -n "$udid" ] || { echo "ios-robust.sh: no simulator \"$want\"" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$udid" || xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" >/dev/null
xcrun simctl ui "$udid" appearance light
xcrun simctl ui "$udid" content_size large
trap 'xcrun simctl ui "$udid" appearance light; xcrun simctl ui "$udid" content_size large' EXIT
xcrun simctl install "$udid" "$app"
log=zig-out/ios-sim/robust.txt
xcrun simctl launch --console-pty --terminate-running-process "$udid" org.ztk.robust >"$log" 2>&1 &
pid=$!

# wait_for TEXT SECONDS ?HINT?: waits for a line of the app. HINT goes
# to the error output when the line does not come.
wait_for() {
    n=0
    until grep -q "$1" "$log" 2>/dev/null; do
        n=$((n + 1))
        if [ "$n" -gt "$2" ]; then
            echo "ios-robust.sh: no line \"$1\"; the output:" >&2
            [ -z "${3:-}" ] || echo "ios-robust.sh: $3" >&2
            cat "$log" >&2
            kill "$pid" 2>/dev/null || true
            exit 1
        fi
        sleep 1
    done
}

# The app turns to landscape and back to portrait by itself.
wait_for "ztk-ios: ready" 60
# lines: the lines of the app, with no carriage return of the pty.
lines() { tr -d '\r' <"$log" | sed -n 's/^ztk-ios: //p'; }
# after_turn ORIENTATION: the first state after the turn with the shape
# of the orientation: the width, the height, and the insets. A state of
# the old shape can come first, when a poll sees a change before the
# rotation ends, so it waits up to 10 seconds for the new shape.
after_turn() {
    n=0
    while :; do
        s=$(lines | awk -v t="turn $1" -v o="$1" '$0 == t {on = 1; next}
            on && $1 == "state" {split($2, d, "x"); if ((o == "landscape") == (d[1] + 0 > d[2] + 0)) {print $2, $4, $6, $8, $10; exit}}' | tr x ' ')
        if [ -n "$s" ] || [ "$n" -ge 10 ]; then echo "$s"; return; fi
        n=$((n + 1))
        sleep 1
    done
}
set -- $(after_turn landscape)
[ "$#" -eq 6 ] && [ "$1" -gt "$2" ] && [ "$4" -gt 0 ] && [ "$6" -gt 0 ] || { echo "ios-robust.sh: no landscape size with the safe areas at the sides ($*)" >&2; exit 1; }
set -- $(after_turn portrait)
[ "$#" -eq 6 ] && [ "$1" -lt "$2" ] && [ "$3" -gt 0 ] || { echo "ios-robust.sh: the app did not turn back to portrait with a top safe area ($*); the output:" >&2; lines >&2; exit 1; }

# The dark mode.
xcrun simctl ui "$udid" appearance dark
wait_for "scheme dark" 10
# The size of text: the label grows.
before=$(lines | sed -n 's/.* label \([0-9]*\)$/\1/p' | tail -1)
xcrun simctl ui "$udid" content_size extra-extra-large
n=0
while :; do
    after=$(lines | sed -n 's/.* label \([0-9]*\)$/\1/p' | tail -1)
    [ "$after" -gt "$before" ] && break
    n=$((n + 1))
    [ "$n" -gt 10 ] && { echo "ios-robust.sh: the label did not grow with the size of text ($before, $after)" >&2; exit 1; }
    sleep 1
done
xcrun simctl ui "$udid" appearance light
xcrun simctl ui "$udid" content_size large

# The background and the foreground: another app comes to the front.
xcrun simctl launch "$udid" com.apple.Preferences >/dev/null
wait_for "ztk-ios: background" 10
xcrun simctl launch "$udid" org.ztk.robust >/dev/null
# A system alert that another app left on the simulator, such as "Open
# in ...?", covers the app, so its scene does not become active and it
# gets no foreground (ztk#993). A restart of the simulator removes it.
wait_for "ztk-ios: foreground" 10 "a system alert on the simulator can keep the app inactive: restart the simulator (xcrun simctl shutdown $udid)"

# A memory warning: libdispatch of the simulator watches this file.
warn=$(xcrun simctl getenv "$udid" SIMULATOR_MEMORY_WARNINGS)
echo 1 >>"$warn"
touch "$warn"
wait_for "ztk-ios: low-memory" 10

# The app still runs.
sleep 2
xcrun simctl terminate "$udid" org.ztk.robust || { echo "ios-robust.sh: the app does not run at the end" >&2; exit 1; }
kill "$pid" 2>/dev/null || true
lines
echo "ios-robust.sh: passed in $want ($udid)"
