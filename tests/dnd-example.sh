#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the checks of tests/dnd-example.tcl on examples/dnd.tcl in
# ztk --headless, in the light and in the dark scheme, and keeps a picture
# of each run in OUT (default: a new folder that is deleted at the end).
# Use: tests/dnd-example.sh [ztk program] [OUT]
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
if [ $# -ge 2 ]; then out="$2"; mkdir -p "$out"; else out="$(mktemp -d)"; trap 'rm -rf "$out"' EXIT; fi
for scheme in light dark; do
    flag=""; [ "$scheme" = dark ] && flag=--dark
    echo "== $scheme"
    "$ztk" --headless $flag --exit-after-frames 2 --screenshot "$out/dnd-$scheme.png" \
        "$root/tests/dnd-example.tcl" "$root/examples/dnd.tcl" "$out/dnd-$scheme.png"
done
