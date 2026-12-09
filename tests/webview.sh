#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Runs the contract of ztk::webview (tests/webview/contract.tcl) with the
# WebKitGTK engine. ztk runs with the headless backend, and GTK draws the
# page offscreen on a private headless weston, so no window opens on the
# desktop. A second run with no engine checks the placeholder.
# Use: tests/webview.sh [ztk program] [script]
# Exit status: 0 passed, 1 failed, 77 when a tool or WebKitGTK is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
script="${2:-$root/tests/webview/contract.tcl}"
command -v weston >/dev/null 2>&1 || { echo "SKIP: weston is not on the path"; exit 77; }
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
ls /usr/lib/libwebkit2gtk-4.*.so.* /usr/lib64/libwebkit2gtk-4.*.so.* /usr/lib/*/libwebkit2gtk-4.*.so.* 2>/dev/null | grep -q . || { echo "SKIP: no WebKitGTK 4.1 or 4.0"; exit 77; }
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
XDG_RUNTIME_DIR="$rt" weston --backend=headless --renderer=pixman --socket=wayland-1 --width=800 --height=600 --idle-time=0 >"$rt/weston.log" 2>&1 &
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
fail=0
XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 GDK_BACKEND=wayland ZTK_WEBVIEW_ENGINE=1 ZTK_WEBVIEW_STATS=1 \
    timeout 120 "$ztk" --headless --clock real --allow webview "$script" >"$rt/out" 2>"$rt/err" || fail=1
cat "$rt/out"
grep -v "MESA\|libEGL\|slow frame\|gdk_seat_get_keyboard\|^$" "$rt/err" | head -20
# The placeholder: no engine, and a clear error for JavaScript.
cat >"$rt/ph.tcl" <<'TCL'
ztk::webview .w -url https://example.org/
pack .w
update
puts "[.w engine] [.w url]"
catch {.w eval 1} m o
puts "[dict get $o -errorcode]"
exit
TCL
out=$("$ztk" --headless --allow webview "$rt/ph.tcl" 2>&1)
[ "$out" = "none https://example.org/
ZTK WEBVIEW NOENGINE" ] || { echo "FAIL: placeholder: $out"; fail=1; }
out=$("$ztk" --headless "$rt/ph.tcl" 2>&1)
case "$out" in *"ztk --allow webview"*) ;; *) echo "FAIL: no grant: $out"; fail=1 ;; esac
[ "$fail" -eq 0 ] && echo "PASS: ztk::webview"
exit "$fail"
