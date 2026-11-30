#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Times a resize of a real window with flex and with grid. It runs ztk
# with the X11 client on a private Xvfb server, makes the window of
# bench/flex-resize.tcl with N widgets, and gives the window a new size
# for each of 300 frames. It prints the frame time of each mode and size
# (p50, p99, max, from `clock microseconds` around `update`), and the
# layout stage of ZTK_FRAME_STATS (p50, p99). The frame includes the CPU
# draw and the copy to the X server.
# FRAMES sets the count of frames.
# Use: tools/flex-resize.sh [ztk] [N ...]     (build with -Doptimize=ReleaseFast)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ $# -gt 0 ] && shift
sizes="${*:-100 1000 5000}"
command -v Xvfb >/dev/null || { echo "SKIP: no Xvfb"; exit 77; }
tmp="$(mktemp -d)"
n=97
while [ -e "/tmp/.X11-unix/X$n" ]; do n=$((n + 1)); done
Xvfb ":$n" -screen 0 1280x1024x24 -nolisten tcp >"$tmp/xvfb.log" 2>&1 &
xpid=$!
trap 'kill $xpid 2>/dev/null; rm -rf "$tmp"' EXIT
i=0
while [ ! -S "/tmp/.X11-unix/X$n" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
cat >"$tmp/run.tcl" <<'TCL'
lassign $argv bench mode n frames
source $bench
flexBench $mode $n
wm geometry . 1000x700
update
set times {}
for {set i 0} {$i < $frames} {incr i} {
    set t0 [clock microseconds]
    wm geometry . [expr {900 + ($i % 60) * 5}]x[expr {650 + ($i % 40) * 4}]
    update
    lappend times [expr {[clock microseconds] - $t0}]
}
set times [lsort -integer $times]
proc ms {us} { format %.3f [expr {$us / 1000.0}] }
set k [llength $times]
puts "frame ms p50 [ms [lindex $times [expr {$k / 2}]]] p99 [ms [lindex $times [expr {$k * 99 / 100}]]] max [ms [lindex $times end]]"
destroy .
TCL
for size in $sizes; do
    for mode in flex grid; do
        env -u WAYLAND_DISPLAY DISPLAY=":$n" XAUTHORITY="$tmp/none" ZTK_FRAME_STATS=1 \
            timeout 300 "$ztk" "$tmp/run.tcl" "$root/bench/flex-resize.tcl" "$mode" "$size" "${FRAMES:-300}" >"$tmp/out" 2>"$tmp/err" || true
        frame="$(grep "^frame ms" "$tmp/out" || echo "no result: $(tail -c 300 "$tmp/err")")"
        layout="$(sed -n 's/^layout: count [0-9]*, p50 \([0-9]*\) us, p99 \([0-9]*\) us.*/layout us p50 \1 p99 \2/p' "$tmp/err")"
        echo "x11 $mode-$size: $frame; $layout"
    done
done
