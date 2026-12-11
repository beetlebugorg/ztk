#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the import probe of the GPU path of Wayland (ztk#2289) with the
# small server of tests/wayland/icon-server.py. The server lists the
# modifiers of the device with linear last, as mutter does, and fails the
# import of the modifiers of DMABUF_REJECT. A failed import of
# create_immed is a protocol error there, as in mutter. Three cases:
#   1. No rejects: ztk uses the first modifier other than linear.
#   2. The first modifier fails: ztk uses the next one, or linear when
#      the device can make one modifier other than linear.
#   3. Each modifier fails, linear too: ztk runs with the CPU renderer.
# In each case ztk exits with status 0 and gets no protocol error.
# Use: tests/wayland-dmabuf-reject.sh [ztk] [modifiers] [render node]
# Exit status: 0 passed, 1 failed, 77 with no ztk, no render node, or no
# Vulkan device that can make one of the modifiers other than linear.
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
printf 'label .l -text dmabuf\npack .l\nupdate\nafter 300 exit\n' >"$rt/t.tcl"

# run NAME REJECT: runs ztk on the server, with linear last in the list.
run() {
    rm -f "$rt/wayland-dmabuf" "$rt/out.json"
    DMABUF_NODE="$node" DMABUF_MODS="$mods,0" DMABUF_REJECT="$2" \
        python3 -I "$root/tests/wayland/icon-server.py" "$rt/wayland-dmabuf" "$rt/out.json" &
    srv=$!
    n=0
    while [ ! -S "$rt/wayland-dmabuf" ] && [ "$n" -lt 50 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    env -u DISPLAY XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-dmabuf ZTK_RENDER_DEBUG=1 ZTK_NO_ANIMATION=1 \
        timeout 20 "$ztk" "$rt/t.tcl" >"$rt/$1.log" 2>&1 || { cat "$rt/$1.log"; echo "FAIL: $1: ztk"; exit 1; }
    wait "$srv"
    srv=""
    cp "$rt/out.json" "$rt/$1.json"
}

run order ""
# The modifiers of the list that the device can make, from the line of
# ZTK_RENDER_DEBUG. A device of another vendor makes none of the default
# list, or linear alone: the test needs one that is not linear.
can=$(sed -n 's/^ztk: the XBGR8888 modifiers that .* can make://p' "$rt/order.log" | tr ' ' '\n' | grep -v '^0*$' | grep -c .)
if grep -q "can make none of the" "$rt/order.log" || [ "$can" -lt 1 ]; then
    echo "SKIP: the Vulkan device can make $can of $mods (linear aside); give its own modifiers as the second argument"
    exit 77
fi
first=$(python3 -I -c 'import json,sys; p=json.load(open(sys.argv[1]))["probes"]; print("%x" % p[0]["modifier"] if p else "")' "$rt/order.json")
[ -n "$first" ] || { cat "$rt/order.log"; echo "FAIL: order: no import probe"; exit 1; }
[ "$first" != 0 ] || { cat "$rt/order.log"; echo "FAIL: order: the probe used linear"; exit 1; }

run next "$first"
run cpu "$mods,0"

python3 -I - "$rt" "$mods" "$first" "$can" <<'PY' || exit 1
import json, os, sys
rt, mods, first, can = sys.argv[1], [int(m, 16) for m in sys.argv[2].split(",")], int(sys.argv[3], 16), int(sys.argv[4])
def load(name):
    return json.load(open(os.path.join(rt, name + ".json"))), open(os.path.join(rt, name + ".log")).read()
def fail(log, msg):
    sys.stdout.write(log)
    sys.exit("FAIL: " + msg)
out, log = load("order")
if not out["dmabufs"] or any(b["modifiers"] != [first] or b.get("error") for b in out["dmabufs"]):
    fail(log, "order: the buffers do not have modifier %x: %s" % (first, out["dmabufs"]))
out, log = load("next")
p = out["probes"]
if len(p) < 2 or p[0] != {"modifier": first, "ok": False} or not p[-1]["ok"]:
    fail(log, "next: probes %s" % p)
second = p[-1]["modifier"]
# With one modifier other than linear, the next one is linear.
if second == first or (can == 1) != (second == 0) or not out["dmabufs"] or any(b["modifiers"] != [second] or b.get("error") for b in out["dmabufs"]):
    fail(log, "next: the buffers do not have modifier %x: %s" % (second, out["dmabufs"]))
if "protocol error" in log:
    fail(log, "next: a protocol error")
out, log = load("cpu")
if out["dmabufs"] or any(q["ok"] for q in out["probes"]) or not out["probes"]:
    fail(log, "cpu: probes %s, dma-bufs %s" % (out["probes"], out["dmabufs"]))
if log.count("ztk: the CPU renderer:") != 1 or "protocol error" in log:
    fail(log, "cpu: no single line of the CPU renderer")
print("PASS: modifier %x first, then %x after a failed import, then the CPU renderer with %d probes" % (first, second, len(out["probes"])))
PY
