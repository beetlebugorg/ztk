#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the GPU path of Wayland with a compositor that lists only a
# modifier that is not linear: ztk runs on the small server of
# tests/wayland/icon-server.py with zwp_linux_dmabuf_v1 version 4. The
# feedback has a render node of this machine as the main device and one
# tranche of XBGR8888 with the modifiers of the device (or of $2). The
# test checks the list that ZTK_RENDER_DEBUG writes, and the format and the
# modifier of each dma-buf that ztk makes.
# Use: tests/wayland-dmabuf.sh [ztk] [modifiers] [render node]
# Exit status: 0 passed, 1 failed, 77 with no ztk, no render node, or no
# Vulkan device that can make one of the modifiers.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
mods="${2:-300000000606010,300000000606011,300000000606014,300000000606015}"
node="${3:-/dev/dri/renderD128}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
[ -e "$node" ] || { echo "SKIP: no render node $node"; exit 77; }
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
srv=""
cleanup() {
    [ -n "$srv" ] && kill "$srv" 2>/dev/null
    rm -rf "$rt"
}
trap cleanup EXIT
DMABUF_NODE="$node" DMABUF_MODS="$mods" python3 -I "$root/tests/wayland/icon-server.py" "$rt/wayland-dmabuf" "$rt/out.json" &
srv=$!
n=0
while [ ! -S "$rt/wayland-dmabuf" ] && [ "$n" -lt 50 ]; do
    sleep 0.1
    n=$((n + 1))
done
printf 'label .l -text dmabuf\npack .l\nupdate\nafter 300 exit\n' >"$rt/t.tcl"
env -u DISPLAY XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-dmabuf ZTK_RENDER_DEBUG=1 ZTK_NO_ANIMATION=1 \
    timeout 20 "$ztk" "$rt/t.tcl" >"$rt/ztk.log" 2>&1 || { cat "$rt/ztk.log"; echo "FAIL: ztk"; exit 1; }
wait "$srv"
srv=""
first="${mods%%,*}"
grep -q "zwp_linux_dmabuf_v1 version 4, main device" "$rt/ztk.log" || { cat "$rt/ztk.log"; echo "FAIL: no dma-buf list"; exit 1; }
grep -q "XB24 $first" "$rt/ztk.log" || { cat "$rt/ztk.log"; echo "FAIL: the list has no XB24 $first"; exit 1; }
if grep -q "can make none of the" "$rt/ztk.log"; then
    echo "SKIP: the Vulkan device can make none of $mods"
    exit 77
fi
python3 -I - "$rt/out.json" "$mods" "$rt/ztk.log" <<'PY' || exit 1
import json, sys
out = json.load(open(sys.argv[1]))
mods = [int(m, 16) for m in sys.argv[2].split(",")]
bufs = out["dmabufs"]
if not bufs:
    sys.stdout.write(open(sys.argv[3]).read())
    sys.exit("FAIL: ztk made no dma-buf")
for b in bufs:
    assert b["format"] == 0x34324258, b
    assert len(b["modifiers"]) == 1 and b["modifiers"][0] in mods, b
print("PASS: %d dma-bufs of XBGR8888 with modifier %x" % (len(bufs), bufs[0]["modifiers"][0]))
PY
