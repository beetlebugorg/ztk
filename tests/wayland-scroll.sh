#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks a scroll of a touchpad on Wayland (ztk#2426): ztk runs on the
# small server of tests/wayland/icon-server.py with SCROLL=1, which
# scrolls with the source finger over two canvases. The canvas with a
# binding of <MouseWheel> gets the scroll in that binding, and the
# canvas with only the bindings of its class scrolls its view.
# Use: tests/wayland-scroll.sh [ztk]
# Exit status: 0 passed, 1 failed, 77 when ztk is not built.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
srv=""
cleanup() {
    [ -n "$srv" ] && kill "$srv" 2>/dev/null
    rm -rf "$rt"
}
trap cleanup EXIT
SCROLL=1 python3 -I "$root/tests/wayland/icon-server.py" "$rt/wayland-scroll" "$rt/scroll.json" &
srv=$!
n=0
while [ ! -S "$rt/wayland-scroll" ] && [ "$n" -lt 50 ]; do
    sleep 0.1
    n=$((n + 1))
done
cat >"$rt/scroll.tcl" <<'TCL'
wm geometry . 200x150
canvas .c -width 100 -height 150 -highlightthickness 0
canvas .d -width 100 -height 150 -highlightthickness 0 -scrollregion {0 0 100 1500} -yscrollincrement 1
pack .c .d -side left
bind .c <MouseWheel> {puts "zoom [expr {%D < 0 ? {down} : {up}}]"}
update
wm title . scroll
after 500 {puts "pan [expr {[.d canvasy 0] > 0}]"; exit}
TCL
env -u DISPLAY XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-scroll ZTK_RENDERER=cpu ZTK_NO_ANIMATION=1 \
    timeout 20 "$ztk" "$rt/scroll.tcl" >"$rt/ztk.log" 2>&1 || { cat "$rt/ztk.log"; echo "FAIL: ztk"; exit 1; }
wait "$srv"
srv=""
printf 'zoom down\npan 1\n' >"$rt/want.txt"
grep -v '^ztk: ' "$rt/ztk.log" | uniq >"$rt/events.txt"
diff "$rt/want.txt" "$rt/events.txt" || { echo "FAIL: the scroll of a touchpad"; exit 1; }
grep -q '"scroll": {"get": 1}' "$rt/scroll.json" || { cat "$rt/scroll.json"; echo "FAIL: get of wl_pointer"; exit 1; }
echo "PASS: a scroll of a touchpad calls a binding of <MouseWheel>, and pans a canvas with only class bindings"
