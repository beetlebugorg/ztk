#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs ztk on a private headless sway and weston, each with one output
# at scale 2 (ztk#2303). At the first update, the snapshot of a canvas
# of 200x120 must be 400x240, and the screen size must be the mode of
# the output divided by 2. The sway output has the mode 1024x768. The
# weston output has the mode 2048x1536, because weston multiplies
# --width and --height by the scale.
# Use: tests/wayland-scale.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
for tool in sway weston; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
pid=
cleanup() {
    [ -n "$pid" ] && kill "$pid" 2>/dev/null && wait "$pid" 2>/dev/null
    rm -rf "$rt"
}
trap cleanup EXIT
fail=0
# run NAME SCREEN COMMAND...: starts the compositor on the socket
# wayland-1, runs the script, and stops the compositor.
run() {
    name=$1 screen=$2
    shift 2
    env XDG_RUNTIME_DIR="$rt" "$@" >"$rt/$name.log" 2>&1 &
    pid=$!
    n=0
    while [ ! -S "$rt/wayland-1" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
    if [ -S "$rt/wayland-1" ]; then
        XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 timeout 20 "$ztk" "$root/tests/scripts/scale.tcl" >"$rt/out" 2>"$rt/err"
        sed "s/^/$name: /" "$rt/out"
        grep -q '^snapshot 400x240$' "$rt/out" || { echo "FAIL: $name: the snapshot is not 400x240"; fail=1; }
        grep -q "^screen $screen\$" "$rt/out" || { echo "FAIL: $name: the screen is not $screen"; fail=1; }
    else
        echo "FAIL: $name has no socket"
        fail=1
    fi
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    pid=
    rm -f "$rt/wayland-1" "$rt/wayland-1.lock"
}
printf 'output HEADLESS-1 resolution 1024x768 scale 2\n' >"$rt/sway.cfg"
run sway 512x384 env WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 WAYLAND_DISPLAY=wayland-1 sway -c "$rt/sway.cfg"
run weston 1024x768 weston --backend=headless --renderer=pixman --socket=wayland-1 --width=1024 --height=768 --scale=2 --idle-time=0
[ "$fail" -eq 0 ] && echo "PASS: the scale 2 on sway and weston"
exit "$fail"
