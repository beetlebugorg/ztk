#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Compares the pixels of the canvas with wish 9.1: tests/canvas-pixels/
# scene.tcl draws the item types and the line styles in wish 9.1 under
# Xvfb and in ztk --headless with --tcl 9.1, each paints the canvas into
# a photo, and the check counts the pixels whose channels differ by
# more than THRESHOLD. ztk smooths the edges and Tk built with no Xft
# does not, so the edges differ: the check fails when more than MAX
# percent of the pixels differ.
# Use: tests/canvas-pixels.sh WISH91 [ztk] [THRESHOLD] [MAX] [KEEP DIR]
#      (WISH91 from tools/build-tk9.sh; needs xvfb-run and a Python 3
#      with Pillow, PYTHON)
# Exit status: 0 pass, 1 fail, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
wish="${1:?use: tests/canvas-pixels.sh WISH91 [ztk] [THRESHOLD] [MAX] [KEEP]}"
ztk="${2:-$root/zig-out/bin/ztk}"
threshold="${3:-64}"
max="${4:-2}"
py="${PYTHON:-python3}"
[ -x "$wish" ] && [ -x "$ztk" ] || { echo "SKIP: no wish 9.1 or ztk"; exit 77; }
command -v xvfb-run >/dev/null || { echo "SKIP: no xvfb-run"; exit 77; }
"$py" -I -c 'import PIL' 2>/dev/null || { echo "SKIP: no Pillow"; exit 77; }
work="${5:-$(mktemp -d)}"
mkdir -p "$work"
xvfb-run -a "$wish" "$root/tests/canvas-pixels/scene.tcl" "$work/wish.png" || exit 1
"$ztk" --headless --tcl 9.1 --allow file,channels "$root/tests/canvas-pixels/scene.tcl" "$work/ztk.png" || exit 1
"$py" -I - "$work/wish.png" "$work/ztk.png" "$threshold" "$max" "$work/diff.png" <<'PY'
import sys
from PIL import Image, ImageChops
a = Image.open(sys.argv[1]).convert("RGB")
b = Image.open(sys.argv[2]).convert("RGB")
t, m = int(sys.argv[3]), float(sys.argv[4])
if a.size != b.size:
    print("FAIL: the sizes differ: wish %dx%d, ztk %dx%d" % (a.size + b.size))
    sys.exit(1)
d = ImageChops.difference(a, b)
mask = d.point(lambda v: 255 if v > t else 0).convert("L")
bad = mask.histogram()[255]
share = 100.0 * bad / (a.size[0] * a.size[1])
mask.save(sys.argv[5])
print("%.2f%% of the pixels differ by more than %d (at most %.2f%%)" % (share, t, m))
sys.exit(0 if share <= m else 1)
PY
