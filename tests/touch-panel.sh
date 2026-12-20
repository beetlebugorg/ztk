#!/bin/sh
# Runs the touch panel example (examples/touch-panel) in ztk --headless at
# 800 by 480 with fingers from ztk::inject: a drag and a glide of the
# list, a long press, a swipe, the keyboard of the screen, the live
# chart, and two fingers on the canvas. With a folder, it writes a
# picture of each page there.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
set -eu
ztk=${1:-zig-out/bin/ztk}
shots=${2:-}
cd "$(dirname "$0")/.."
"$ztk" --headless --allow event,file tests/touch-panel.tcl examples/touch-panel/main.tcl $shots
