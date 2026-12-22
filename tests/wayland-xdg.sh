#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the events of xdg-shell 4 to 6: ztk runs on the small server of
# tests/wayland/icon-server.py with XDG set, so the test needs no
# compositor and never touches the desktop session.
#
# 1. xdg_wm_base version 6: ztk binds it, the first window stays in the
#    size of configure_bounds, and a suspended window sends no buffer and
#    asks for no frame callback until the server shows it again.
# 2. xdg_wm_base version 2: ztk binds it and draws as before.
# 3. wm minsize, wm maxsize, and wm resizable: the size limits have the
#    height of the drawn title bar, each step of a change is valid, and
#    a change reaches the server with no other change of the window.
# Use: tests/wayland-xdg.sh [ztk]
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

# Runs the script $3 on a server with xdg_wm_base version $1 and the
# bounds $2, and leaves the record in $rt/out.json.
run() {
    rm -f "$rt/wayland-xdg" "$rt/out.json"
    XDG="$1" BOUNDS="$2" python3 -I "$root/tests/wayland/icon-server.py" "$rt/wayland-xdg" "$rt/out.json" &
    srv=$!
    n=0
    while [ ! -S "$rt/wayland-xdg" ] && [ "$n" -lt 50 ]; do
        sleep 0.1
        n=$((n + 1))
    done
    env -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-xdg ZTK_RENDERER=cpu \
        timeout 20 "$ztk" "$3" >"$rt/ztk.log" 2>&1 || { cat "$rt/ztk.log"; echo "FAIL: ztk"; exit 1; }
    wait "$srv"
    srv=""
}

cat >"$rt/six.tcl" <<'EOF2'
frame .f -width 500 -height 100
pack .f
label .l -text 0
pack .l
update
proc count {n} {
    if {$n == 0} return
    .l configure -text $n
    update
    after 30 [list count [expr {$n - 1}]]
}
after 300 {wm title . suspend}
after 600 {count 10}
after 1200 {wm title . resume}
after 1700 exit
EOF2
run 6 300x200 "$rt/six.tcl"
python3 -I - "$rt/out.json" <<'PY' || exit 1
import json, sys
x = json.load(open(sys.argv[1]))["xdg"]
assert x["bound"] == 6, x
assert "error" not in x, x
assert x["first"][0] == 300, ("the first size is not in the bounds", x)
assert x["before"]["buffers"] >= 1, x
# One callback can be on its way when the server suspends the window.
assert x["suspended"]["buffers"] == 0 and x["suspended"]["callbacks"] <= 1, ("a suspended window drew", x)
assert x["after"]["buffers"] >= 1, ("no frame after the suspended state", x)
print("PASS: xdg_wm_base 6: bounds, suspended, and the frame after it")
PY

cat >"$rt/two.tcl" <<'EOF2'
frame .f -width 500 -height 100
pack .f
label .l -text 0
pack .l
after 300 {.l configure -text 1}
after 700 exit
EOF2
run 2 300x200 "$rt/two.tcl"
python3 -I - "$rt/out.json" <<'PY' || exit 1
import json, sys
x = json.load(open(sys.argv[1]))["xdg"]
assert x["bound"] == 2, x
assert "error" not in x, x
assert x["first"][0] == 500, x
assert x["before"]["buffers"] >= 2, x
print("PASS: xdg_wm_base 2: the window draws as before")
PY

cat >"$rt/limits.tcl" <<'EOF2'
wm geometry . 400x300
frame .f
place .f -x 0 -y 0
wm minsize . 300 200
update
puts [winfo y .f]
after 300 {wm maxsize . 600 450}
after 600 {wm minsize . 350 250; wm maxsize . 380 280}
after 900 {wm resizable . 0 0}
after 1200 {wm geometry . 360x260}
after 1500 {wm resizable . 1 1; wm maxsize . 900 900}
after 1900 exit
EOF2
run 2 300x200 "$rt/limits.tcl"
python3 -I - "$rt/out.json" "$(grep -m1 '^[0-9]*$' "$rt/ztk.log")" <<'PY' || exit 1
import json, sys
x = json.load(open(sys.argv[1]))["xdg"]
bar = int(sys.argv[2])
assert bar > 20, bar
assert "error" not in x, x
got = [(tuple(v["min"]), tuple(v["max"])) for v in x["limits"]]
h = lambda w, v: (w, v + bar)
if got[0] == ((0, 0), (0, 0)):
    got = got[1:]  # a commit before the first frame
want = [
    (h(300, 200), (0, 0)),
    (h(300, 200), h(600, 450)),
    (h(350, 250), h(380, 280)),
    (h(380, 280), h(380, 280)),
    (h(360, 260), h(360, 260)),
    (h(350, 250), h(900, 900)),
]
assert got == want, ("limits", got, want)
print("PASS: the size limits with the title bar")
PY
