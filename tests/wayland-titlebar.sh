#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the settings of the desktop for the title bar that ztk draws: a
# private headless weston, which draws no frame, and a private session bus
# with the settings portal of tests/wayland/settings-portal.py. The test
# never touches the desktop session or its bus.
#
# 1. With no portal, the buttons are at the right.
# 2. With the layout "close,minimize:", they are at the left, and after a
#    SettingChanged with ":close" there is one button at the right.
#
# With a folder as the second word, the test also writes a picture of each
# case there. That needs weston-screenshooter.
# Use: tests/wayland-titlebar.sh [ztk] [folder]
# Exit status: 0 passed, 1 failed, 77 when a program is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
shots="${2:-}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
for p in weston dbus-run-session python3; do
    command -v "$p" >/dev/null 2>&1 || { echo "SKIP: $p is not on the path"; exit 77; }
done
python3 -I -c 'import dbus, gi' 2>/dev/null || { echo "SKIP: python3 has no dbus or gi"; exit 77; }
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
wpid=""
cleanup() {
    [ -n "$wpid" ] && kill "$wpid" 2>/dev/null
    wait 2>/dev/null
    rm -rf "$rt"
}
trap cleanup EXIT
printf '[shell]\nbackground-color=0xff3d4f63\npanel-position=none\n' >"$rt/weston.ini"
env -u DISPLAY -u WAYLAND_DISPLAY -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$rt" weston --config="$rt/weston.ini" \
    --backend=headless --renderer=pixman --socket=wayland-1 --width=800 --height=600 --idle-time=0 --debug >"$rt/weston.log" 2>&1 &
wpid=$!
n=0
while [ ! -S "$rt/wayland-1" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
[ -S "$rt/wayland-1" ] || { echo "FAIL: weston has no socket"; tail -5 "$rt/weston.log"; exit 1; }

# The widgets of ztk::titlebar have the room between the buttons, so the
# box of their frame shows the side of the buttons.
cat >"$rt/bar.tcl" <<'EOF2'
wm title . "The title of a report that is too long for the bar of its window"
wm geometry . 400x200
proc room {} {
    set tb [ztk::titlebar .]
    after 200 [list show $tb]
}
proc show {tb} {
    set x [winfo x $tb]
    puts "[expr {$x / 30}] [expr {([winfo width .] - $x - [winfo width $tb]) / 30}]"
    flush stdout
    destroy $tb
}
after 300 room
after 5000 room
after 5600 exit
EOF2

run() {
    env -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 ZTK_RENDERER=cpu ZTK_NO_ANIMATION=1 "$@" &
    app=$!
    if [ -n "$shots" ]; then
        for k in 1 2; do
            sleep 2.4
            rm -f "$rt"/wayland-screenshot-*.png
            (cd "$rt" && env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 weston-screenshooter >/dev/null 2>&1)
            cp "$rt"/wayland-screenshot-*.png "$shots/titlebar-$case-$k.png"
        done
    fi
    wait "$app"
}
fail=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS: $1"; else echo "FAIL: $1: got '$2', not '$3'"; cat "$rt/err"; fail=1; fi
}
# The room at the left and at the right, in buttons of about 32 pixels.
case=default
run timeout 20 "$ztk" "$rt/bar.tcl" >"$rt/out" 2>"$rt/err"
check "with no portal, three buttons at the right" "$(tr '\n' ',' <"$rt/out")" "0 3,0 3,"
case=portal
run timeout 20 dbus-run-session -- sh -c 'python3 -I "$1" close,minimize: :close 3.2 & p=$!
sleep 1
"$2" "$3"
kill $p' sh "$root/tests/wayland/settings-portal.py" "$ztk" "$rt/bar.tcl" >"$rt/out" 2>"$rt/err"
check "the layout of the portal, and its change" "$(tr '\n' ',' <"$rt/out")" "2 0,0 1,"
[ "$fail" -eq 0 ] && echo "PASS: the settings of the title bar"
exit "$fail"
