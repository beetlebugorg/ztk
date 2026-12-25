#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Moves a window of the X11 client of ztk with `wm geometry` and from outside,
# and compares the place that the script gets with the place of the X server.
# It runs with no window manager, and with openbox when it is on the path.
# Use: tests/x11-place.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
for tool in Xvfb xdotool xwininfo xprop; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d /tmp/ztkx11.XXXX)"
pids=""
cleanup() {
    for p in $pids; do kill "$p" 2>/dev/null; done
    wait 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT
fail=0
answer=""

# Sends a line to the script, and waits for its answer in `answer`.
ask() {
    rm -f "$tmp/answer"
    echo "$1" >"$tmp/part" && mv "$tmp/part" "$tmp/ask"
    k=0
    while [ ! -f "$tmp/answer" ] && [ "$k" -lt 50 ]; do sleep 0.1; k=$((k + 1)); done
    answer=$(cat "$tmp/answer" 2>/dev/null)
}
# The place of the client area: from the server, and from the script.
places() {
    # xdotool counts the frame of a window manager two times.
    server=$(xwininfo -id "$w" | sed -n 's/.*Absolute upper-left [XY]: *//p' | tr '\n' ' ')
    ask 'list [winfo rootx .] [winfo rooty .]'
}
same() {
    places
    if [ "$server" = "$answer " ]; then echo "ok   $wm: $1: $answer"; else echo "FAIL $wm: $1: the server has $server, the script $answer"; fail=1; fi
}
frame() {
    ask 'wm geometry .'
    if [ "$answer" = "$2" ]; then echo "ok   $wm: $1: $answer"; else echo "FAIL $wm: $1: wm geometry gives $answer, not $2"; fail=1; fi
}

for wm in none openbox; do
    [ "$wm" = none ] || command -v "$wm" >/dev/null 2>&1 || { echo "SKIP: no $wm"; continue; }
    n=90
    while [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ]; do n=$((n + 1)); done
    Xvfb ":$n" -screen 0 1000x700x24 -nolisten tcp >"$tmp/xvfb.log" 2>&1 &
    pids="$pids $!"
    k=0
    while [ ! -S "/tmp/.X11-unix/X$n" ] && [ "$k" -lt 50 ]; do sleep 0.1; k=$((k + 1)); done
    export DISPLAY=":$n"
    [ "$wm" = none ] || { HOME=$tmp "$wm" >"$tmp/wm.log" 2>&1 & pids="$pids $!"; sleep 1; }
    env -u WAYLAND_DISPLAY XAUTHORITY="$tmp/none" timeout 60 "$ztk" "$root/tests/scripts/x11-place.tcl" "$tmp" >"$tmp/out" 2>&1 &
    pids="$pids $!"
    w=$(timeout 10 xdotool search --sync --name '^ztk place$' | head -n 1)
    [ -n "$w" ] || { echo "FAIL $wm: no window"; cat "$tmp/out"; exit 1; }
    sleep 1
    same "the place at the start"
    frame "the place at the start" 300x200+120+90
    if [ "$wm" = none ]; then
        # The size of a frame that comes late, with no move of the window.
        xprop -id "$w" -f _NET_FRAME_EXTENTS 32c -set _NET_FRAME_EXTENTS '4, 4, 24, 4'
        sleep 0.3
        frame "a frame that comes late" 300x200+116+66
        same "a frame that comes late"
        xprop -id "$w" -remove _NET_FRAME_EXTENTS
    fi
    ask 'wm geometry . +40+60'
    frame "a move, at once" 300x200+40+60
    same "a move"
    sleep 0.5
    frame "a move, later" 300x200+40+60
    same "a move, later"
    ask 'wm geometry . 320x240+500+300'
    sleep 0.5
    frame "a move and a size" 320x240+500+300
    same "a move and a size"
    ask 'wm geometry . -0-0'
    sleep 0.5
    frame "the corner" 320x240-0-0
    same "the corner"
    ask 'wm geometry . +10+20'
    xdotool windowmove "$w" 200 150
    sleep 0.5
    frame "a move from outside" 320x240+200+150
    same "a move from outside"
    ask 'wm minsize . 100 100; wm withdraw .; update; wm deiconify .'
    sleep 0.5
    same "after withdraw and deiconify"
    ask exit
done
[ "$fail" -eq 0 ] && echo "PASS: the place of a window on X11"
exit "$fail"
