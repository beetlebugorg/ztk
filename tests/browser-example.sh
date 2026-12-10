#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs the checks of tests/browser-example.tcl on examples/browser/main.tcl
# in ztk --headless, in the light and in the dark scheme, with the layout
# of the toolbar in a new folder, and keeps a picture of each run in OUT
# (default: that folder, which is deleted at the end).
# Use: tests/browser-example.sh [ztk program] [OUT]
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
if [ $# -ge 2 ]; then out="$2"; mkdir -p "$out"; else out="$tmp"; fi
for scheme in light dark; do
    echo "== $scheme"
    "$ztk" --headless --size 1000x600 --screenshot "$out/browser-$scheme.png" \
        "$root/examples/browser/main.tcl" -scheme "$scheme" \
        -layout "$tmp/toolbar-$scheme.txt" -test "$root/tests/browser-example.tcl"
done
