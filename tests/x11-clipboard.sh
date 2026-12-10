#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Copies text from one ztk to another through the CLIPBOARD selection of
# a private Xvfb server: a short text in one property, and a text of
# 1,000,000 characters with the INCR protocol.
# Use: tests/x11-clipboard.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
command -v Xvfb >/dev/null 2>&1 || { echo "SKIP: Xvfb is not on the path"; exit 77; }
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d /tmp/ztkx11.XXXX)"
# A free display number.
n=90
while [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ]; do n=$((n + 1)); done
Xvfb ":$n" -screen 0 800x600x24 -nolisten tcp >"$tmp/xvfb.log" 2>&1 &
xpid=$!
spid=""
cleanup() {
    [ -n "$spid" ] && kill "$spid" 2>/dev/null
    kill "$xpid" 2>/dev/null
    wait "$xpid" 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT
k=0
while [ ! -S "/tmp/.X11-unix/X$n" ] && [ "$k" -lt 50 ]; do sleep 0.1; k=$((k + 1)); done
[ -S "/tmp/.X11-unix/X$n" ] || { echo "FAIL: Xvfb has no socket"; exit 1; }
script="$root/tests/scripts/x11-clipboard.tcl"
run() { env -u WAYLAND_DISPLAY DISPLAY=":$n" XAUTHORITY="$tmp/none" timeout 30 "$ztk" "$script" "$@"; }
fail=0
for size in 200 1000000; do
    stop="$tmp/stop$size"
    run set "$size" "$stop" >"$tmp/set$size" 2>"$tmp/err" &
    spid=$!
    k=0
    while ! grep -q '^set' "$tmp/set$size" 2>/dev/null && [ "$k" -lt 50 ]; do sleep 0.1; k=$((k + 1)); done
    got=$(run get "$size" x 2>>"$tmp/err")
    touch "$stop"
    wait "$spid"
    spid=""
    echo "$got"
    [ "$got" = "get $size 1" ] || { echo "FAIL: the text of $size characters"; fail=1; }
done
grep -v '^frames:\|slow frame' "$tmp/err" | grep . && { echo "FAIL: stderr above"; fail=1; }
[ "$fail" -eq 0 ] && echo "PASS: the CLIPBOARD selection, with INCR for 1,000,000 characters"
exit "$fail"
