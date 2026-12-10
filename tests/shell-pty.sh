#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Starts `ztk` with no script on a pseudo terminal, where it runs the
# shell of ztcl in raw mode, sends `exit`, and checks the exit status and
# that the output has no internal error. Build ztk with
# -Doptimize=ReleaseSafe for the full check: the stack protector of that
# mode found the write of glibc tcgetattr past the termios of Zig (ztk#922).
# The window needs no display: the test unsets WAYLAND_DISPLAY and DISPLAY.
# Use: tests/shell-pty.sh [ztk]
# Exit status: 0 passed, 1 failed, 77 with no ztk or no script(1).
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
command -v script >/dev/null || { echo "SKIP: no script(1)"; exit 77; }
out="$(mktemp)"
trap 'rm -f "$out"' EXIT
# The shell reads `exit` from the pty after a short wait.
(sleep 2; printf 'exit\r') | env -u WAYLAND_DISPLAY -u DISPLAY ZTK_HEADLESS=1 \
    timeout 20 script -qefc "$ztk --headless" /dev/null >"$out" 2>&1
status=$?
if grep -q "internal error\|SIGILL\|SIGSEGV\|panic" "$out" || [ "$status" -ne 0 ]; then
    tr -d '\r' <"$out" | tail -5
    echo "FAIL: the shell on a pty ended with status $status"
    exit 1
fi
echo "PASS: the shell started on a pty in raw mode and ended with exit"
