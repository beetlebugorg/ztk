#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs each probe of the canvas, tests/canvas/NAME.tcl, in ztk --headless
# and compares its output with NAME.out, the output of Tk 8.6.18 for the
# same script (docs/dev/canvas-audit.md). A probe whose name starts with
# tk9 runs with --tcl 9.1, and its NAME.out is the output of Tk 9.1.0.
# Use: tests/canvas-diff.sh                  (after: zig build)
#      tests/canvas-diff.sh --oracle TCLSH   writes each NAME.out of Tk 8.6
#                                            again from a tclsh with Tk
#      tests/canvas-diff.sh --oracle9 TCLSH  the same for the tk9 probes,
#                                            from wish9.1
#                                            (tools/build-tk9.sh)
# Exit status: 0 pass, 1 fail, 77 when the build is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="$root/zig-out/bin/ztk"
dir="$root/tests/canvas"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
if [ "${1:-}" = --oracle ] || [ "${1:-}" = --oracle9 ]; then
    tclsh="${2:?$1 needs a tclsh with Tk}"
    for t in "$dir"/*.tcl; do
        case "$(basename "$t")" in
        tk9*) [ "$1" = --oracle9 ] || continue ;;
        *) [ "$1" = --oracle ] || continue ;;
        esac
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
    case "$name" in tk9*) tcl=9.1 ;; *) tcl=8.6 ;; esac
    "$ztk" --headless --tcl "$tcl" "$t" 2>&1 | tr -d '\r' > "$work/$name.ztk"
    if diff -u "${t%.tcl}.out" "$work/$name.ztk" > "$work/$name.diff"; then
        echo "ok: $name"
    else
        echo "FAIL: $name: the lines of Tk (-) and of ztk (+):"
        head -40 "$work/$name.diff"
        fail=1
    fi
done
exit $fail
