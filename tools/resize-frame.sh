#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Times the frames of a window during a resize. It makes the window of
# bench/resize.tcl with N widgets for each mode, gives the window a new
# size for each of FRAMES frames (300 by default), and prints:
#   ui: the time of `update` after `wm geometry` (p50, p99, max, in ms);
#   the stages of ZTK_FRAME_STATS on the UI thread: style (with the
#   measure of the styles), layout, paint (the display list), render
#   (the hand-over to the render thread), in us;
#   draw: the raster and the copy or the GPU submit and present of the
#   render thread, in us.
# BACKEND is x11 (a private Xvfb, the CPU renderer), wayland-cpu, or
# wayland-vulkan (a private headless sway on a render node, as in
# tests/wayland-gpu.sh). The compositor and the X server are private, so
# no window opens on the desktop of the user.
# Use: tools/resize-frame.sh BACKEND [ztk] [N ...]
#   MODES="grid pack" FRAMES=300 NODE=/dev/dri/renderD128 PERF=1 PERF_DIR=DIR (perf record -e cycles:u)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
backend="${1:?backend: x11, wayland-cpu, or wayland-vulkan}"
shift
ztk="${1:-$root/zig-out/bin/ztk}"
[ $# -gt 0 ] && shift
sizes="${*:-100 1000 5000}"
modes="${MODES:-grid pack}"
frames="${FRAMES:-300}"
node="${NODE:-/dev/dri/renderD128}"
tmp="$(mktemp -d /tmp/ztkrf.XXXX)"
chmod 700 "$tmp"
spid=""
cleanup() {
    [ -n "$spid" ] && kill "$spid" 2>/dev/null
    for p in $(pgrep -f "sway -c $tmp/sway.conf"); do kill "$p" 2>/dev/null; done
    rm -rf "$tmp"
}
trap cleanup EXIT
case "$backend" in
x11)
    n=97
    while [ -e "/tmp/.X11-unix/X$n" ]; do n=$((n + 1)); done
    Xvfb ":$n" -screen 0 1280x1024x24 -nolisten tcp >"$tmp/x.log" 2>&1 &
    spid=$!
    i=0
    while [ ! -S "/tmp/.X11-unix/X$n" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
    set -- env -u WAYLAND_DISPLAY DISPLAY=":$n" XAUTHORITY="$tmp/none"
    ;;
wayland-cpu | wayland-vulkan)
    printf 'output HEADLESS-1 resolution 1280x1024\ndefault_border none\n' >"$tmp/sway.conf"
    env XDG_RUNTIME_DIR="$tmp" WLR_BACKENDS=headless WLR_RENDERER=gles2 WLR_RENDER_DRM_DEVICE="$node" WLR_LIBINPUT_NO_DEVICES=1 \
        dbus-run-session -- sway -c "$tmp/sway.conf" >"$tmp/sway.log" 2>&1 &
    spid=$!
    i=0
    while [ ! -S "$tmp/wayland-1" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
    r=cpu
    [ "$backend" = wayland-vulkan ] && r=vulkan
    set -- env -u DISPLAY XDG_RUNTIME_DIR="$tmp" WAYLAND_DISPLAY=wayland-1 ZTK_RENDERER="$r"
    ;;
*) echo "unknown backend $backend" >&2; exit 2 ;;
esac
cat >"$tmp/run.tcl" <<'TCL'
lassign $argv bench mode n frames
source $bench
resizeBench $mode $n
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
set k [llength $times]
proc ms {us} { format %.2f [expr {$us / 1000.0}] }
puts "ui ms p50 [ms [lindex $times [expr {$k / 2}]]] p99 [ms [lindex $times [expr {$k * 99 / 100}]]] max [ms [lindex $times end]] size [winfo width .]x[winfo height .]"
destroy .
TCL
for size in $sizes; do
    for mode in $modes; do
        pre=""
        [ "${PERF:-}" = 1 ] && pre="perf record -q -e cycles:u -g --user-callchains -o ${PERF_DIR:-.}/perf-$backend-$mode-$size.data --"
        "$@" ZTK_FRAME_STATS=1 timeout 600 $pre "$ztk" "$tmp/run.tcl" "$root/bench/resize.tcl" "$mode" "$size" "$frames" >"$tmp/out" 2>"$tmp/err" || true
        ui="$(grep '^ui ms' "$tmp/out" || echo "no result: $(tail -c 200 "$tmp/err")")"
        st="$(grep -E "^(events|style|layout|paint|render|frame|draw|frames):" "$tmp/err" | sed -E 's/count [0-9]+, //; s/ us//g' | tr '\n' ';')"
        echo "$backend $mode-$size: $ui; $st"
    done
done
