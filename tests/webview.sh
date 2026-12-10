#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the contract of ztk::webview (tests/webview/contract.tcl) with the
# engine of the system. ztk runs with the headless backend. On Linux, GTK
# draws the page offscreen on a private headless weston; on macOS,
# WKWebView draws it in a window off the screen; on Windows (Git Bash),
# WebView2 draws it into a visual of Windows.UI.Composition that no window
# shows. No window shows on the desktop. A second run with no engine
# checks the placeholder.
# Use: tests/webview.sh [ztk program] [script]
# Exit status: 0 passed, 1 failed, 77 when a tool or the engine is missing.
# macOS needs no tool: WebKit is part of the system. Windows needs the
# WebView2 Runtime.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
# Windows: the program is ztk.exe.
[ -x "$ztk" ] || [ ! -x "$ztk.exe" ] || ztk="$ztk.exe"
script="${2:-$root/tests/webview/contract.tcl}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
fail=0
# The placeholder: no engine, and a clear error for JavaScript.
placeholder() {
    cat >"$1/ph.tcl" <<'TCL'
ztk::webview .w -url https://example.org/
pack .w
update
puts "[.w engine] [.w url]"
catch {.w eval 1} m o
puts "[dict get $o -errorcode]"
exit
TCL
    out=$("$ztk" --headless --allow webview "$1/ph.tcl" 2>&1)
    [ "$out" = "none https://example.org/
ZTK WEBVIEW NOENGINE" ] || { echo "FAIL: placeholder: $out"; fail=1; }
    out=$("$ztk" --headless "$1/ph.tcl" 2>&1)
    case "$out" in *"ztk --allow webview"*) ;; *) echo "FAIL: no grant: $out"; fail=1 ;; esac
}
# Windows: WebView2 draws offscreen on a thread of its own, with no
# compositor.
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*)
    reg query "HKLM\\SOFTWARE\\WOW6432Node\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}" >/dev/null 2>&1 ||
        reg query "HKCU\\SOFTWARE\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}" >/dev/null 2>&1 ||
        { echo "SKIP: no WebView2 Runtime"; exit 77; }
    rt="$(mktemp -d "${TMPDIR:-/tmp}/ztkrt.XXXX")"
    trap 'rm -rf "$rt"' EXIT
    ZTK_WEBVIEW_ENGINE=1 ZTK_WEBVIEW_STATS=1 \
        timeout 120 "$ztk" --headless --clock real --allow webview "$script" >"$rt/out" 2>"$rt/err" || fail=1
    cat "$rt/out"
    grep -v "window_impl\|^$" "$rt/err" | head -20
    ZTK_WEBVIEW_ENGINE=1 timeout 120 "$ztk" --headless --clock real --allow webview "$root/tests/webview/input.tcl" 2>"$rt/err" || fail=1
    placeholder "$rt"
    [ "$fail" -eq 0 ] && echo "PASS: ztk::webview"
    exit "$fail"
    ;;
esac
# macOS: WKWebView draws offscreen in the main run loop of the headless
# backend, with no compositor.
if [ "$(uname -s)" = Darwin ]; then
    rt="$(mktemp -d /tmp/ztkrt.XXXX)"
    trap 'rm -rf "$rt"' EXIT
    ZTK_WEBVIEW_ENGINE=1 ZTK_WEBVIEW_STATS=1 \
        "$ztk" --headless --clock real --allow webview "$script" >"$rt/out" 2>"$rt/err" || fail=1
    cat "$rt/out"
    grep -v "slow frame\|^$" "$rt/err" | head -20
    ZTK_WEBVIEW_ENGINE=1 "$ztk" --headless --clock real --allow webview "$root/tests/webview/input.tcl" || fail=1
    placeholder "$rt"
    [ "$fail" -eq 0 ] && echo "PASS: ztk::webview"
    exit "$fail"
fi
command -v weston >/dev/null 2>&1 || { echo "SKIP: weston is not on the path"; exit 77; }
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
XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 GDK_BACKEND=wayland ZTK_WEBVIEW_ENGINE=1 ZTK_WEBVIEW_STATS=1 \
    timeout 120 "$ztk" --headless --clock real --allow webview "$script" >"$rt/out" 2>"$rt/err" || fail=1
cat "$rt/out"
grep -v "MESA\|libEGL\|slow frame\|gdk_seat_get_keyboard\|^$" "$rt/err" | head -20
placeholder "$rt"
[ "$fail" -eq 0 ] && echo "PASS: ztk::webview"
exit "$fail"
