#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the state suspended of xdg-shell 6 (ztk#1030): ztk runs on the
# small server of tests/wayland/icon-server.py, so the test needs no
# compositor and never touches the desktop session.
#
# 1. Two toplevels: each one stops its frame callbacks while the server
#    has it suspended, and draws again after it, with no event of the user.
# 2. Two toplevels that start suspended still draw their first frame,
#    which maps them.
# 3. With xdg_wm_base version 2, which has no such state, both draw each
#    change.
# Use: tests/wayland-suspended.sh [ztk]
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

# Runs the script $2 on the server with START=$1 and version $3 (6), with
# the record in $rt/out.json.
run() {
    rm -f "$rt/wayland-xdg" "$rt/out.json"
    XDG="${3:-6}" START="$1" python3 -I "$root/tests/wayland/icon-server.py" "$rt/wayland-xdg" "$rt/out.json" &
    srv=$!
    n=0
    while [ ! -S "$rt/wayland-xdg" ] && [ "$n" -lt 50 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    env -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-xdg ZTK_RENDERER=cpu \
        timeout 20 "$ztk" "$2" >"$rt/ztk.log" 2>&1 || { cat "$rt/ztk.log"; echo "FAIL: ztk"; exit 1; }
    wait "$srv"
    srv=""
}

# The text changes while the window is suspended and never after it, so
# only the end of the state can give the frame.
cat >"$rt/two.tcl" <<'EOF2'
toplevel .t
foreach w {. .t} l {.l .t.l} { label $l -text 0; pack $l }
proc count {n} {
    if {$n == 0} return
    .l configure -text $n
    .t.l configure -text $n
    after 30 [list count [expr {$n - 1}]]
}
after 400 {wm title . suspend; wm title .t suspend}
after 700 {count 10}
after 1300 {wm title . resume; wm title .t resume}
after 1800 exit
EOF2
run normal "$rt/two.tcl"
python3 -I - "$rt/out.json" <<'PY' || exit 1
import json, sys
x = json.load(open(sys.argv[1]))["xdg"]
assert len(x) == 2, x
for name, t in zip(("the main window", "the second toplevel"), x):
    assert t["before"]["buffers"] >= 1, (name, t)
    # One callback can be on its way when the server suspends the window.
    assert t["suspended"]["callbacks"] <= 1, (name + ": frames while suspended", t)
    assert t["after"]["buffers"] >= 1, (name + ": no frame after the suspended state", t)
print("PASS: two toplevels draw again after the suspended state")
PY

cat >"$rt/start.tcl" <<'EOF2'
label .l -text 0; pack .l
toplevel .t; label .t.l -text 0; pack .t.l
after 700 exit
EOF2
run suspended "$rt/start.tcl"
python3 -I - "$rt/out.json" <<'PY' || exit 1
import json, sys
x = json.load(open(sys.argv[1]))["xdg"]
assert len(x) == 2 and all(t["before"]["buffers"] >= 1 for t in x), ("a window that starts suspended has no frame", x)
print("PASS: two toplevels that start suspended draw their first frame")
PY

cat >"$rt/old.tcl" <<'EOF2'
label .l -text 0; pack .l
toplevel .t; label .t.l -text 0; pack .t.l
after 300 {.l configure -text 1; .t.l configure -text 1}
after 700 exit
EOF2
run normal "$rt/old.tcl" 2
python3 -I - "$rt/out.json" <<'PY' || exit 1
import json, sys
x = json.load(open(sys.argv[1]))["xdg"]
assert len(x) == 2 and all(t["before"]["buffers"] >= 2 for t in x), ("version 2", x)
print("PASS: two toplevels draw on xdg_wm_base version 2")
PY
