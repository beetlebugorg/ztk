#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Opens two toplevels of ztk on a private Xvfb server with the X11 client
# of ztk: each one is an X window with its title, the keys go to the
# window with the input focus, a WM_DELETE_WINDOW message to the second
# one runs its command, and `destroy` removes its window.
# Use: tests/x11-windows.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
for tool in Xvfb xdotool python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d /tmp/ztkx11.XXXX)"
# A free display number.
n=90
while [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ]; do n=$((n + 1)); done
Xvfb ":$n" -screen 0 800x600x24 -nolisten tcp >"$tmp/xvfb.log" 2>&1 &
xpid=$!
zpid=""
cleanup() {
    [ -n "$zpid" ] && kill "$zpid" 2>/dev/null
    kill "$xpid" 2>/dev/null
    wait "$xpid" 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT
k=0
while [ ! -S "/tmp/.X11-unix/X$n" ] && [ "$k" -lt 50 ]; do sleep 0.1; k=$((k + 1)); done
[ -S "/tmp/.X11-unix/X$n" ] || { echo "FAIL: Xvfb has no socket"; exit 1; }
export DISPLAY=":$n"
cmd="$tmp/cmd"
env -u WAYLAND_DISPLAY XAUTHORITY="$tmp/none" timeout 40 "$ztk" "$root/tests/scripts/toplevels.tcl" "$cmd" >"$tmp/out" 2>"$tmp/err" &
zpid=$!
find_win() {
    k=0
    w=""
    while [ -z "$w" ] && [ "$k" -lt 50 ]; do w=$(xdotool search --name "^$1\$" 2>/dev/null | head -n 1); sleep 0.1; k=$((k + 1)); done
    echo "$w"
}
main=$(find_win 'ztk main')
second=$(find_win 'ztk second')
fail=0
[ -n "$main" ] || { echo "FAIL: no main window"; fail=1; }
[ -n "$second" ] || { echo "FAIL: no second window"; fail=1; }
[ "$fail" -eq 0 ] || { cat "$tmp/err"; exit 1; }
sleep 0.5
xdotool windowfocus --sync "$second"
sleep 0.3
xdotool type 'ab'
xdotool windowfocus --sync "$main"
sleep 0.3
xdotool type 'cd'
sleep 0.5
echo report >"$cmd"
sleep 0.5
python3 -I "$root/tests/x11/delete-window.py" "$DISPLAY" "$second"
sleep 0.5
echo destroy >"$cmd"
sleep 0.5
left=$(xdotool search --name '^ztk second$' 2>/dev/null)
[ -z "$left" ] || { echo "FAIL: the second window exists after destroy"; fail=1; }
echo quit >"$cmd"
wait "$zpid"
zpid=""
cat "$tmp/out"
check() { grep -q "$1" "$tmp/out" || { echo "FAIL: no line with: $1"; fail=1; }; }
check '^focus .t$'
check '^main=cd second=ab$'
check '^close .t$'
check '^destroyed 0$'
grep -v '^frames:\|slow frame' "$tmp/err" | grep . && { echo "FAIL: stderr above"; fail=1; }
[ "$fail" -eq 0 ] && echo "PASS: two X windows, their titles, keys, close, and destroy"
exit "$fail"
