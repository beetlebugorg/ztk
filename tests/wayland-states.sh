#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Maximizes a window of ztk on a private headless weston with
# `wm state . zoomed`, and puts it back with `wm state . normal`.
# Use: tests/wayland-states.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
for tool in weston; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
cap="systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 --"
$cap env XDG_RUNTIME_DIR="$rt" weston --backend=headless --renderer=pixman --socket=wayland-1 --width=800 --height=600 --idle-time=0 >"$rt/weston.log" 2>&1 &
pid=$!
cleanup() {
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    rm -rf "$rt"
}
trap cleanup EXIT
n=0
while [ ! -S "$rt/wayland-1" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
[ -S "$rt/wayland-1" ] || { echo "FAIL: the compositor has no socket"; exit 1; }
export XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1
timeout 20 "$ztk" "$root/tests/scripts/states.tcl" >"$rt/out" 2>"$rt/err"
cat "$rt/out"
grep -v "slow frame\|CPU renderer" "$rt/err" | head -20
fail=0
check() { grep -q "$1" "$rt/out" || { echo "FAIL: no line with: $1"; fail=1; }; }
check '^before normal '
check '^zoomed zoomed 1 800$'
check '^normal normal '
before=$(sed -n 's/^before normal //p' "$rt/out")
after=$(sed -n 's/^normal normal //p' "$rt/out")
[ -n "$before" ] && [ "$before" = "$after" ] || { echo "FAIL: the width $before became $after"; fail=1; }
[ "$fail" -eq 0 ] && echo "PASS: wm state zoomed and normal"
exit "$fail"
