#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the window of `ztk code claude` on the headless backend, with
# /bin/sh in place of Claude Code: the output of the program on the
# terminal, a typed line, a new size, the panel, and the program that
# `ztk code claude` runs itself. It needs a ztcl with the module
# ztcl::code::claude (zig build --fork=PATH-OF-ZTCL).
# Use: tests/code-claude.sh [ztk] [folder of the screenshots]
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
[ "$(uname -s)" = Linux ] || { echo "SKIP: the check runs on Linux"; exit 77; }
cap="systemd-run --user --scope -q -p MemoryMax=4G -p MemorySwapMax=0 --"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
shots="${2:-$work}"
fail=0
want() {
    if grep -qxF "$2" "$1"; then echo "ok: $2"; else echo "FAIL: $1 has no line '$2'"; fail=1; fi
}
for level in interp process; do
    log="$work/$level.log"
    timeout 60 $cap "$ztk" --headless --allow exec,clock,socket,env,thread,event --exit-after-frames 30 \
        --screenshot "$shots/code-claude-$level.png" "$root/tests/code-claude/check.tcl" $level >"$log" 2>&1
    want "$log" "status: exit 0"
    want "$log" "isolation: $level"
    want "$log" "screen: hi ✓ ok|ab✓|26 74|got ab✓"
    want "$log" "tools: {✓ Read src/parse.zig} {✓ Edit src/parse.zig} {✗ Bash zig build test} {● Grep parseWord}"
    want "$log" "tasks: {✓ Read the parser} {→ Fix the bug} {· Run the tests}"
    want "$log" "files: src/parse.zig"
    want "$log" "tokens: tokens 1200 in · 340 out"
    want "$log" "size: 74 26"
    want "$log" "panel off: 0"
    want "$log" "panel on: 2"
done
# `ztk code claude` with its own capabilities and the level process.
timeout 30 $cap "$ztk" --headless --exit-after-frames 4 --screenshot "$shots/code-claude.png" \
    code claude -program /bin/sh -- -c 'echo from-sh; sleep 1' >"$work/run.log" 2>&1
want "$work/run.log" "frames: 4"
[ -s "$shots/code-claude.png" ] && echo "ok: the screenshot" || { echo "FAIL: no screenshot"; fail=1; }
out="$($cap "$ztk" --headless code nosuch 2>&1)"
case "$out" in *"code claude"*) echo "ok: the usage of ztk code" ;; *) echo "FAIL: $out"; fail=1 ;; esac
exit $fail
