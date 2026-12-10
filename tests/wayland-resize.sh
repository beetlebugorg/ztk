#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks a live resize on Wayland: ztk runs on the small server of
# tests/wayland/icon-server.py with RESIZE set, which sends a run of
# configures as a compositor does during a drag of the window edge. The
# first commit after the ack of each configure must have the window
# geometry of that configure and a buffer at least that large: no
# stretched or stale frame.
# Use: tests/wayland-resize.sh [ztk]
# Exit status: 0 passed, 1 failed, 77 when ztk is not built.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
srv=""
cleanup() {
    [ -n "$srv" ] && kill "$srv" 2>/dev/null
    rm -rf "$rt"
}
trap cleanup EXIT
sizes="400x300,420x310,450x330,480x350,470x340,430x320,500x400,640x480,320x240,360x260"
RESIZE="$sizes" SRV_DEBUG=${SRV_DEBUG:-} python3 -I "$root/tests/wayland/icon-server.py" "$rt/wayland-resize" "$rt/resize.json" &
srv=$!
n=0
while [ ! -S "$rt/wayland-resize" ] && [ "$n" -lt 50 ]; do
    sleep 0.1
    n=$((n + 1))
done
cat >"$rt/resize.tcl" <<'EOF2'
pack [label .l -text "Live resize"] -fill both -expand 1
pack [button .b -text OK] -side bottom
after 2000 exit
EOF2
env -u DISPLAY XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-resize ZTK_RENDERER=cpu \
    timeout 20 "$ztk" "$rt/resize.tcl" >"$rt/ztk.log" 2>&1 || { cat "$rt/ztk.log"; echo "FAIL: ztk"; exit 1; }
wait "$srv"
srv=""
python3 -I - "$rt/resize.json" "$sizes" <<'PY' || exit 1
import json, sys
got = json.load(open(sys.argv[1]))["resize"]
want = [[int(v) for v in s.split("x")] for s in sys.argv[2].split(",")]
assert [c["size"] for c in got] == want, ("configures", got)
for c in got:
    assert "geometry" in c, ("no commit after the ack", c)
    assert c["geometry"] == c["size"], ("geometry", c)
    b = c["buffer"]
    assert b is not None and b[0] >= c["size"][0] and b[1] >= c["size"][1], ("buffer", c)
print("PASS: %d configures, each committed at its size" % len(got))
PY
