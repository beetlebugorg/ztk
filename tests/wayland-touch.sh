#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the touch screen on Wayland: ztk runs on the small server of
# tests/wayland/icon-server.py with TOUCH=1, which has a seat with only
# wl_touch. The server sends a finger that goes down, moves, and goes
# up, and a second finger that the compositor cancels; then the seat
# loses the touch screen. The test compares the events of the script
# and checks that ztk got and released the wl_touch. Before that, a
# finger taps an entry of a menu, which is an xdg_popup on Wayland, and a
# menu closes under a finger; the tap after that must press a button.
# Use: tests/wayland-touch.sh [ztk]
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
TOUCH=1 python3 -I "$root/tests/wayland/icon-server.py" "$rt/wayland-touch" "$rt/touch.json" &
srv=$!
n=0
while [ ! -S "$rt/wayland-touch" ] && [ "$n" -lt 50 ]; do
    sleep 0.1
    n=$((n + 1))
done
cat >"$rt/touch.tcl" <<'TCL'
wm geometry . 200x150
proc wait ms {after $ms {set ::waited 1}; vwait ::waited}
proc finger args {wm title . "finger $args"; wait 300}
menu .m -tearoff 0
foreach x {one two three} {.m add command -label $x -command [list puts "menu $x"]}
proc entry i {list 20 [expr {[.m yposition $i] + 6}]}
ttk::button .b -text b -command {puts button}
place .b -x 0 -y 100 -width 200 -height 50
update
wait 300
tk_popup .m 10 10
wait 300
finger tap popup {*}[entry 1]
puts "closed [expr {![winfo ismapped .m]}]"
tk_popup .m 10 10
wait 300
finger down popup {*}[entry 2]
.m unpost
wait 300
finger up popup {*}[entry 2]
# The title bar that ztk draws is above the widgets.
finger tap top 100 [expr {125 + [winfo rooty .] - [winfo y .]}]
destroy .m .b
foreach e {<<TouchBegan>> <<TouchMoved>> <<TouchEnded>>} {
    bind . $e [list puts "$e %d %x %y"]
}
bind . <ButtonPress-1> {puts "press %x %y"}
bind . <B1-Motion> {puts "motion %x %y"}
bind . <ButtonRelease-1> {puts "release %x %y"}
update
wm title . touch
after 500 exit
TCL
env -u DISPLAY XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-touch ZTK_RENDERER=cpu ZTK_NO_ANIMATION=1 \
    timeout 20 "$ztk" "$rt/touch.tcl" >"$rt/ztk.log" 2>&1 || { cat "$rt/ztk.log"; echo "FAIL: ztk"; exit 1; }
wait "$srv"
srv=""
cat >"$rt/want.txt" <<'TXT'
menu two
closed 1
button
<<TouchBegan>> 0 50 80
press 50 80
<<TouchMoved>> 0 90 110
motion 90 110
<<TouchEnded>> 0 90 110
release 90 110
<<TouchBegan>> 1 120 100
press 120 100
<<TouchEnded>> 1 120 100
release 120 100
TXT
# The notes of ztk on stderr, such as a missing session bus, are not events.
grep -v '^ztk: ' "$rt/ztk.log" >"$rt/events.txt"
diff "$rt/want.txt" "$rt/events.txt" || { echo "FAIL: the events of the fingers"; exit 1; }
grep -q '"touch": {"get": 1, "release": 1}' "$rt/touch.json" || { cat "$rt/touch.json"; echo "FAIL: get and release of wl_touch"; exit 1; }
echo "PASS: wl_touch gives the touch and pointer events of 2 fingers, a cancel, and a release, and a tap picks an entry of a menu"
