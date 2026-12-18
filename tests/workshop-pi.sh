#!/bin/sh
# Bundles tests/workshop-pi.tcl with the Workshop and only the
# capabilities of the board (clock, event, socket, channels), and runs it
# headless. A bundle has exactly its --allow; the ztk program always adds
# file. Run: tests/workshop-pi.sh [ztk]
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
ztk="${1:-zig-out/bin/ztk}"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
"$ztk" bundle -o "$dir/app" --allow clock,event,socket,channels tests/workshop-pi.tcl examples/workshop >/dev/null
out="$(env -u WAYLAND_DISPLAY -u DISPLAY ZTK_HEADLESS=1 timeout 120 "$dir/app" 2>&1)" || { printf '%s\n' "$out" >&2; exit 1; }
printf '%s\n' "$out" | tail -1
