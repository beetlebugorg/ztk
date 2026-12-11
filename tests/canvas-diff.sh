#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs each probe of the canvas, tests/canvas/NAME.tcl, in ztk --headless
# and compares its output with NAME.out, the output of Tk 8.6.18 for the
# same script (docs/dev/canvas-audit.md).
# Use: tests/canvas-diff.sh                  (after: zig build)
#      tests/canvas-diff.sh --oracle TCLSH   writes each NAME.out again
#                                            from a tclsh with Tk
# Exit status: 0 pass, 1 fail, 77 when the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
dir="$root/tests/canvas"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
if [ "${1:-}" = --oracle ]; then
    tclsh="${2:?--oracle needs a tclsh with Tk}"
    for t in "$dir"/*.tcl; do
        { echo 'package require Tk'; cat "$t"; } > "$work/run.tcl"
        "$tclsh" "$work/run.tcl" | tr -d '\r' > "${t%.tcl}.out"
        echo "wrote ${t%.tcl}.out"
    done
    exit 0
fi
[ -x "$ztk" ] || [ -x "$ztk.exe" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
fail=0
for t in "$dir"/*.tcl; do
    name="$(basename "$t" .tcl)"
    "$ztk" --headless --tcl 8.6 "$t" 2>&1 | tr -d '\r' > "$work/$name.ztk"
    if diff -u "${t%.tcl}.out" "$work/$name.ztk" > "$work/$name.diff"; then
        echo "ok: $name"
    else
        echo "FAIL: $name: the lines of Tk (-) and of ztk (+):"
        head -40 "$work/$name.diff"
        fail=1
    fi
done
exit $fail
