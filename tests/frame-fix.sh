#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs tests/scripts/frame-fix.tcl in `ztk --headless` and fails on a
# line FAIL or on a crash.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
ztk=${1:-$root/zig-out/bin/ztk}
out=$(timeout 60 "$ztk" --headless "$root/tests/scripts/frame-fix.tcl" 2>&1); rc=$?
echo "$out"
[ $rc -eq 0 ] && ! echo "$out" | grep -q FAIL
