#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the first WebGPU frame in Safari on macOS (issue 674): the
# playground of zig-out/web with ?renderer=webgpu runs a label, and a
# script that fails before its first frame. For each one, the picture of
# frame 1 must equal the picture after a second draw of the same scene
# (`redraw()`) in the box of the preview, and the preview must have no
# black. Not in CI (no Safari
# there): run it by hand on a Mac.
#
# Safari needs "Allow JavaScript from Apple Events" (Settings, Advanced,
# "Show features for web developers", then Developer), and the terminal
# needs the permission to control Safari. The test opens its pages in the
# front window of Safari and makes pictures of that window only.
# Use: tests/safari-first-frame.sh      (after: zig build wasm)
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
[ "$(uname)" = Darwin ] || { echo "SKIP: macOS only"; exit 77; }
[ -f "$root/zig-out/web/ztk.wasm" ] || { echo "SKIP: build the web files first: zig build wasm"; exit 77; }
py="${PYTHON:-python3}"
"$py" -c 'import PIL' 2>/dev/null || { echo "SKIP: python needs PIL (PYTHON=...)"; exit 77; }
work="$(mktemp -d)"
port=$("$py" -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
[ -x "$root/zig-out/bin/ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
"$root/zig-out/bin/ztk" --headless --allow socket,event "$root/tools/serve.tcl" "$port" "$root/zig-out/web" >/dev/null 2>&1 &
server=$!
trap 'kill $server 2>/dev/null; rm -rf "$work"' EXIT
sleep 1
js() { osascript -e "tell application \"Safari\" to do JavaScript \"$1\" in current tab of front window"; }
go() { osascript -e "tell application \"Safari\" to set URL of current tab of front window to \"$1\"" >/dev/null; }
enc() { printf '%s' "$1" | base64 | tr '+/' '-_' | tr -d '=\n'; }
# A picture of the front window of Safari.
shot() {
    wid=$(osascript -e 'tell application "Safari" to id of front window')
    screencapture -x -o -l "$wid" "$work/$1.png"
}
fail=0
n=0
for case in "label:label .l -text {First frame}; pack .l" "fails:expr {1/0}"; do
    name=${case%%:*}
    code=${case#*:}
    n=$((n + 1))
    go "http://127.0.0.1:$port/index.html?renderer=webgpu&light&n=$n#code=$(enc "$code")"
    sleep 1
    js "document.getElementById('run').click(); 'ok'" >/dev/null
    sleep 5
    renderer=$(js "document.getElementById('renderer').textContent")
    # The box of the preview in the picture: device pixels, below the toolbar.
    box=$(js "const r = document.getElementById('screen').getBoundingClientRect(), k = devicePixelRatio, t = outerHeight - innerHeight; [r.left * k, (r.top + t) * k, r.right * k, (r.bottom + t) * k].map(Math.round).join(' ')")
    shot "$name-1"
    js "window.ztk.redraw(); 'ok'" >/dev/null
    sleep 1
    shot "$name-2"
    got=$("$py" -I - "$work/$name-1.png" "$work/$name-2.png" $box <<'PY'
import sys
from PIL import Image, ImageChops
# The two pictures of the window: frame 1, and the same scene drawn again.
box = tuple(int(v) for v in sys.argv[3:7])
a, b = (Image.open(p).convert("RGB").crop(box) for p in sys.argv[1:3])
same = ImageChops.difference(a, b).getbbox() is None
# Pure black: the preview of a label or of an empty window has none.
px = a.get_flattened_data() if hasattr(a, "get_flattened_data") else a.getdata()
black = sum(1 for r, g, bl in px if r + g + bl < 30) / (a.width * a.height)
print(f"{'same' if same else 'differ'} black={black:.3f}")
PY
)
    case "$got" in
        "same black=0.0"*) echo "ok: $name ($renderer): frame 1 equals frame 2, no black" ;;
        *) echo "FAIL: $name ($renderer): $got"; fail=1 ;;
    esac
done
exit $fail
