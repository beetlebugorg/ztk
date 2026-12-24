#!/bin/sh
# Runs programs that change the size of their window while it is maximized, on a
# Weston with no screen. Weston ends a client that commits another size than the
# one of its maximized state, so each program must still be there at its end,
# with the size of the compositor.
# Use: tests/wayland-maximized.sh [ztk]
# Exit status: 0 passed, 1 failed, 77 with no weston.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
ztk=${1:-$root/zig-out/bin/ztk}
command -v weston >/dev/null 2>&1 || { echo "SKIP: weston is not on the path"; exit 77; }
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
rt=$(mktemp -d)
chmod 700 "$rt"
wpid=""
trap '[ -n "$wpid" ] && kill "$wpid" 2>/dev/null; rm -rf "$rt"' EXIT
XDG_RUNTIME_DIR="$rt" weston --backend=headless --width=720 --height=1280 --shell=desktop-shell.so \
    --socket=wayland-max --idle-time=0 >"$rt/weston.log" 2>&1 &
wpid=$!
n=0
while [ ! -S "$rt/wayland-max" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
sleep 1
bad=0
i=0
while read -r line; do
    i=$((i + 1))
    cat >"$rt/max.tcl" <<EOF
label .l -text Hello
pack .l
after 2500 {puts "[winfo width .] [expr {[winfo height .] > 700 ? "high" : "low"}]"; exit}
$line
EOF
    got=$(env -u DISPLAY XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-max ZTK_RENDERER=cpu \
        timeout 20 "$ztk" "$rt/max.tcl" 2>"$rt/err")
    [ "$got" = "720 high" ] || { echo "FAIL: $line: \"$got\" $(grep -m1 error "$rt/err")"; bad=1; }
done <<'EOF'
wm geometry . 700x1200; wm attributes . -zoomed 1
wm attributes . -zoomed 1; after 1000 {wm geometry . 500x500}
wm attributes . -zoomed 1; after 1000 {pack [frame .f -width 900 -height 1400]}
wm attributes . -zoomed 1; after 1000 {wm minsize . 300 300}
wm attributes . -fullscreen 1; after 1000 {wm geometry . 900x1400}
EOF
[ "$bad" = 0 ] || exit 1
echo "PASS: $i programs kept the size of the compositor"
