#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Opens two toplevels of ztk on a private headless sway: each one is a
# window of the compositor with its title, the keys go to the window with
# the focus, the close button of the second one runs its WM_DELETE_WINDOW
# command, and `destroy` removes its window.
# Use: tests/wayland-toplevels.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
for tool in sway swaymsg dbus-run-session wtype python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
cap="systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 --"
printf 'output HEADLESS-1 resolution 800x600\n' >"$rt/sway.conf"
$cap env XDG_RUNTIME_DIR="$rt" WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
    dbus-run-session -- sway -c "$rt/sway.conf" >"$rt/sway.log" 2>&1 &
pid=$!
cleanup() {
    for p in $(pgrep -f "sway -c $rt/sway.conf"); do kill "$p" 2>/dev/null; done
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    rm -rf "$rt"
}
trap cleanup EXIT
n=0
while [ ! -S "$rt/wayland-1" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
[ -S "$rt/wayland-1" ] || { echo "FAIL: the compositor has no socket"; exit 1; }
export XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1
sock=$(ls "$rt"/sway-ipc.*.sock 2>/dev/null | head -n 1)
msg() { swaymsg -s "$sock" "$@" >/dev/null; }
titles() { swaymsg -s "$sock" -t get_tree -r | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") and n.get("type") == "con": print(n["name"])
    for c in n.get("nodes", []) + n.get("floating_nodes", []): walk(c)
walk(json.load(sys.stdin))' | sort | tr '\n' ' '; }
cmd="$rt/cmd"
timeout 40 "$ztk" "$root/tests/scripts/toplevels.tcl" "$cmd" >"$rt/out" 2>"$rt/err" &
zpid=$!
sleep 1
wtype -s 6000 x &
sleep 2
fail=0
t=$(titles)
[ "$t" = "ztk main ztk second " ] || { echo "FAIL: the windows are \"$t\""; fail=1; }
msg '[title="^ztk second$"] focus'
sleep 0.5
wtype 'ab'
msg '[title="^ztk main$"] focus'
sleep 0.5
wtype 'cd'
sleep 0.5
echo report >"$cmd"
sleep 1
msg '[title="^ztk second$"] kill'
sleep 1
echo destroy >"$cmd"
sleep 1
t=$(titles)
[ "$t" = "ztk main " ] || { echo "FAIL: after destroy the windows are \"$t\""; fail=1; }
echo quit >"$cmd"
wait "$zpid"
cat "$rt/out"
check() { grep -q "$1" "$rt/out" || { echo "FAIL: no line with: $1"; fail=1; }; }
check '^focus .t$'
check '^main=xcd second=ab$\|^main=cd second=ab$'
check '^close .t$'
check '^destroyed 0$'
grep -v 'slow frame' "$rt/err" | grep -q . && { echo "stderr:"; grep -v 'slow frame' "$rt/err"; }
[ "$fail" -eq 0 ] && echo "PASS: two toplevels, their titles, keys, close, and destroy"
exit "$fail"
