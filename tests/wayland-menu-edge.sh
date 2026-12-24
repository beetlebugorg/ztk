#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Posts a menu and its submenu near the edges of a window that fills the
# screen of a private headless weston: with the kiosk shell, and with
# `wm attributes . -fullscreen` in the desktop shell. weston does not
# flip or slide a popup, so ztk must place it (ztk#2563).
# Use: tests/wayland-menu-edge.sh [ztk program]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
command -v weston >/dev/null 2>&1 || { echo "SKIP: weston is not on the path"; exit 77; }
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
pid=""
stop() {
    [ -n "$pid" ] && { kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; }
    pid=""
}
trap 'stop; rm -rf "$rt"' EXIT
fail=0
for shell in kiosk desktop; do
    env XDG_RUNTIME_DIR="$rt" weston --backend=headless --renderer=pixman --shell="$shell" --socket="$shell" --width=720 --height=1280 --idle-time=0 >"$rt/weston.log" 2>&1 &
    pid=$!
    n=0
    while [ ! -S "$rt/$shell" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
    [ -S "$rt/$shell" ] || { echo "FAIL: weston with the $shell shell has no socket"; exit 1; }
    env -u DISPLAY XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY="$shell" ZTK_RENDERER=cpu timeout 20 "$ztk" "$root/tests/scripts/menu-edge.tcl" full >"$rt/out" 2>/dev/null
    stop
    [ "$(cat "$rt/out")" = "window 720x1280
at 100
done" ] || { echo "FAIL: the menus with the $shell shell"; cat "$rt/out"; fail=1; }
done
[ "$fail" -eq 0 ] && echo "PASS: a menu and its submenu stay on the screen of weston"
exit "$fail"
