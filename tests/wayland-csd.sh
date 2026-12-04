#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Checks the title bar that ztk draws on a Wayland compositor with no
# server-side decorations. Each compositor is private and headless, with
# its own runtime folder, so the test never touches the desktop session.
#
# 1. weston has no xdg-decoration: the content of tests/scripts/csd.tcl
#    must start below a drawn bar, in "." and in a second toplevel.
# 2. sway has server-side decorations: the content must start at 0.
# 3. sway with ZTK_WAYLAND_CSD=1: a click of the virtual pointer on the
#    close button of the drawn bar must run WM_DELETE_WINDOW.
# 4. sway with ZTK_WAYLAND_CSD=1: `wm minsize` and `wm resizable` limit a
#    drag of the corner (tests/scripts/csd-limits.tcl).
# 5. sway with ZTK_WAYLAND_CSD=1: a floating window has a shadow in the
#    margin around its geometry, and a tiled one has no margin
#    (tests/scripts/csd-margin.tcl). It needs grim and swaybg.
#
# With the word "shots", the test also writes linux-csd-light.png and
# linux-csd-dark.png of examples/platform-gallery.tcl on weston at scale
# 2 into docs/site/shots. That needs weston-screenshooter and a Python
# with Pillow in PYTHON (default python3).
# Use: tests/wayland-csd.sh [ztk] [shots]
# Exit status: 0 passed, 1 failed, 77 when weston is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
shots="${2:-}"
pointer="$(dirname "$ztk")/ztk-test-pointer"
command -v weston >/dev/null 2>&1 || { echo "SKIP: weston is not on the path"; exit 77; }
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
cap="systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 --"
rt="$(mktemp -d /tmp/ztkrt.XXXX)"
chmod 700 "$rt"
wpid=""
spid=""
cleanup() {
    # Stop only the compositors of this test, by process number.
    [ -n "$wpid" ] && kill "$wpid" 2>/dev/null
    for p in $(pgrep -f "sway -c $rt/sway.conf"); do kill "$p" 2>/dev/null; done
    [ -n "$spid" ] && kill "$spid" 2>/dev/null
    wait 2>/dev/null
    rm -rf "$rt"
}
trap cleanup EXIT
fail=0

# Waits for the socket of a compositor in a runtime folder.
wait_socket() {
    n=0
    while [ ! -S "$1/wayland-1" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
    [ -S "$1/wayland-1" ]
}

# Starts weston in the folder $1 with the scale $2 and the size $3 x $4.
start_weston() {
    mkdir -p "$1"
    chmod 700 "$1"
    printf '[shell]\nbackground-color=0xff3d4f63\npanel-position=none\n' >"$1/weston.ini"
    env XDG_RUNTIME_DIR="$1" weston --config="$1/weston.ini" --backend=headless --renderer=pixman \
        --socket=wayland-1 --width="$3" --height="$4" --scale="$2" --idle-time=0 --debug >"$1/weston.log" 2>&1 &
    wpid=$!
    wait_socket "$1" || { echo "FAIL: weston has no socket"; tail -5 "$1/weston.log"; exit 1; }
}

stop_weston() {
    kill "$wpid" 2>/dev/null
    wait "$wpid" 2>/dev/null
    wpid=""
}

# 1. weston: the drawn bar.
start_weston "$rt/w" 1 800 600
out="$($cap env XDG_RUNTIME_DIR="$rt/w" WAYLAND_DISPLAY=wayland-1 timeout 30 "$ztk" "$root/tests/scripts/csd.tcl" 2>"$rt/w/ztk.err" & p=$!; sleep 2; kill $p 2>/dev/null; wait $p 2>/dev/null)"
stop_weston
echo "weston: $out"
top="$(echo "$out" | sed -n 's/^top \([0-9]*\) width.*/\1/p')"
if [ -n "$top" ] && [ "$top" -gt 20 ]; then
    echo "PASS: on weston the content starts below a drawn title bar of $top pixels"
else
    echo "FAIL: on weston the content starts at '$top': the drawn title bar is missing"
    cat "$rt/w/ztk.err"
    fail=1
fi
second="$(echo "$out" | sed -n 's/^second \([0-9]*\)$/\1/p')"
if [ -n "$second" ] && [ "$second" -eq "$top" ]; then
    echo "PASS: on weston a second toplevel has the drawn title bar too"
else
    echo "FAIL: on weston the content of the second toplevel starts at '$second'"
    fail=1
fi

# 2 and 3. sway: server-side decorations, and the forced drawn bar.
if command -v sway >/dev/null 2>&1 && command -v dbus-run-session >/dev/null 2>&1; then
    printf 'output HEADLESS-1 resolution 800x600\ndefault_border none\n' >"$rt/sway.conf"
    $cap env XDG_RUNTIME_DIR="$rt" WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
        dbus-run-session -- sway -c "$rt/sway.conf" >"$rt/sway.log" 2>&1 &
    spid=$!
    wait_socket "$rt" || { echo "FAIL: sway has no socket"; exit 1; }
    out="$(env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 timeout 30 "$ztk" "$root/tests/scripts/csd.tcl" 2>&1 & p=$!; sleep 2; kill $p 2>/dev/null; wait $p 2>/dev/null)"
    echo "sway: $out"
    if echo "$out" | grep -q '^top 0 ' && echo "$out" | grep -qx 'second 0'; then
        echo "PASS: on sway the compositor draws the frame, and the content starts at 0"
    else
        echo "FAIL: on sway the content does not start at 0"
        fail=1
    fi
    if [ -x "$pointer" ]; then
        env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 ZTK_WAYLAND_CSD=1 timeout 30 "$ztk" "$root/tests/scripts/csd.tcl" >"$rt/forced" 2>&1 &
        app=$!
        sleep 1.5
        line="$(sed -n 's/^top \([0-9]*\) width \([0-9]*\)$/\1 \2/p' "$rt/forced")"
        bar="${line% *}"
        width="${line#* }"
        if [ -n "$line" ] && [ "$bar" -gt 20 ]; then
            # The close button is a box of 24 pixels at the right of the bar.
            x=$((width - (bar - 24) / 2 - 12))
            y=$((bar / 2))
            env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 "$pointer" move "$x" "$y" wait 300 down wait 100 up wait 800 >/dev/null 2>&1
        fi
        sleep 0.5
        kill "$app" 2>/dev/null
        wait "$app" 2>/dev/null
        echo "sway with ZTK_WAYLAND_CSD=1: $(tr '\n' ' ' <"$rt/forced")"
        if grep -qx closed "$rt/forced"; then
            echo "PASS: a click on the close button of the drawn bar ran WM_DELETE_WINDOW"
        else
            echo "FAIL: a click on the close button did not close the window"
            fail=1
        fi
    else
        echo "SKIP: the close button: build the pointer first: zig build test-pointer"
    fi
    # 4. The limits: `wm minsize . 300 200` counts the content, so the
    #    window is at least 200 pixels high below the bar. A drag of the
    #    corner of the floating window toward the top left stops there.
    #    After `wm resizable . 0 0`, a drag outward does not change the size.
    if [ -x "$pointer" ]; then
        printf 'for_window [title="ztk limits"] floating enable\n' >>"$rt/sway.conf"
        env XDG_RUNTIME_DIR="$rt" SWAYSOCK="$(ls "$rt"/sway-ipc*)" swaymsg reload >/dev/null 2>&1
        env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 ZTK_WAYLAND_CSD=1 timeout 30 "$ztk" "$root/tests/scripts/csd-limits.tcl" >"$rt/limits" 2>&1 &
        app=$!
        sleep 1.2
        # sway puts a new floating window in the middle of the output.
        start="$(sed -n 's/^start \([0-9]*\) \([0-9]*\) \([0-9]*\)$/\1 \2 \3/p' "$rt/limits")"
        if [ -n "$start" ]; then
            set -- $start
            x0=$(((800 - $1) / 2))
            y0=$(((600 - $2) / 2))
            bar=$3
            env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 "$pointer" move $((x0 + $1 - 2)) $((y0 + $2 - 2)) wait 300 down wait 100 glide $((x0 + 50)) $((y0 + 50)) wait 100 up wait 300 >/dev/null 2>&1
            sleep 2.3
            env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 "$pointer" move $((x0 + 300 - 2)) $((y0 + 200 + bar - 2)) wait 300 down wait 100 glide 780 580 wait 100 up wait 300 >/dev/null 2>&1
        fi
        wait "$app" 2>/dev/null
        echo "sway limits: $(grep -v '^ztk:' "$rt/limits" | tr '\n' ' ')"
        want_h=$((200 + ${bar:-0}))
        if [ -n "$start" ] && grep -qx "min 300 $want_h" "$rt/limits" && grep -qx "fixed 300 $want_h" "$rt/limits"; then
            echo "PASS: wm minsize counts the content below the drawn bar, and wm resizable . 0 0 keeps the size"
        else
            echo "FAIL: the limits: want min 300 $want_h and fixed 300 $want_h"
            fail=1
        fi
    fi
    # 5. The margin: a floating window has a shadow outside its geometry,
    #    and the content starts at the geometry. A tiled window has no
    #    margin: its content reaches the left edge of the output. sway
    #    gives no pointer input outside the geometry, so the resize from
    #    the margin has a unit test (src/tests/titlebar.zig).
    if command -v grim >/dev/null 2>&1 && command -v swaybg >/dev/null 2>&1; then
        sock="$(ls "$rt"/sway-ipc*)"
        msg() { env XDG_RUNTIME_DIR="$rt" SWAYSOCK="$sock" swaymsg "$@" >/dev/null 2>&1; }
        msg 'for_window [title="ztk margin"] floating enable'
        msg 'output HEADLESS-1 bg #ffffff solid_color'
        env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 ZTK_WAYLAND_CSD=1 timeout 30 "$ztk" "$root/tests/scripts/csd-margin.tcl" >"$rt/margin" 2>&1 &
        app=$!
        sleep 1.5
        env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 grim -t ppm "$rt/floating.ppm"
        msg '[title="ztk margin"] floating disable'
        sleep 1.5
        env XDG_RUNTIME_DIR="$rt" WAYLAND_DISPLAY=wayland-1 grim -t ppm "$rt/tiled.ppm"
        wait "$app" 2>/dev/null
        res="$(python3 -I - "$rt/floating.ppm" "$rt/tiled.ppm" "$(sed -n 's/^start //p' "$rt/margin")" <<'PY'
import sys
def load(path):
    d = open(path, "rb").read()
    head = d.split(b"\n", 3)
    w, h = map(int, head[1].split())
    return w, h, head[3]
def px(img, x, y):
    w, _, data = img
    i = (y * w + x) * 3
    return tuple(data[i:i + 3])
ww, wh = map(int, sys.argv[3].split())
fl = load(sys.argv[1])
# sway puts the geometry in the middle of the 800x600 output.
x0 = (800 - ww) // 2
y0 = (600 - wh) // 2
mid = y0 + wh // 2
shadow = px(fl, x0 - 3, mid)[0]
far = px(fl, x0 - 30, mid)
inside = px(fl, x0 + 2, mid)
ok = 0 < shadow < 255 and far == (255, 255, 255) and inside == (0x33, 0x66, 0xcc)
ti = load(sys.argv[2])
edge = px(ti, 1, 300)
ok = ok and edge == (0x33, 0x66, 0xcc)
print("ok" if ok else "bad", "shadow", shadow, "far", far, "inside", inside, "tiled edge", edge)
PY
)"
        echo "sway margin: $res"
        if [ "${res%% *}" = ok ]; then
            echo "PASS: a floating window has a shadow in its margin, and a tiled window has no margin"
        else
            echo "FAIL: the margin of the drawn frame"
            fail=1
        fi
    else
        echo "SKIP: the margin: grim or swaybg is not on the path"
    fi
else
    echo "SKIP: sway parts: sway or dbus-run-session is not on the path"
fi

# The pictures of the docs.
if [ "$shots" = shots ]; then
    py="${PYTHON:-python3}"
    command -v weston-screenshooter >/dev/null 2>&1 || { echo "FAIL: shots need weston-screenshooter"; exit 1; }
    for scheme in light dark; do
        flag=""
        [ "$scheme" = dark ] && flag="--dark"
        # weston puts a new window at a random place, so a window that is
        # partly off the output gets a new try.
        try=0
        done=0
        while [ "$try" -lt 10 ] && [ "$done" -eq 0 ]; do
            try=$((try + 1))
            dir="$rt/s-$scheme-$try"
            start_weston "$dir" 2 2400 1600
            env XDG_RUNTIME_DIR="$dir" WAYLAND_DISPLAY=wayland-1 ZTK_NO_ANIMATION=1 timeout 30 "$ztk" $flag "$root/examples/platform-gallery.tcl" >/dev/null 2>&1 &
            app=$!
            sleep 3
            (cd "$dir" && env XDG_RUNTIME_DIR="$dir" WAYLAND_DISPLAY=wayland-1 weston-screenshooter >/dev/null 2>&1)
            kill "$app" 2>/dev/null
            wait "$app" 2>/dev/null
            stop_weston
            shot="$(ls "$dir"/wayland-screenshot-*.png 2>/dev/null | head -n 1)"
            [ -n "$shot" ] || { echo "FAIL: weston-screenshooter wrote no picture"; exit 1; }
            # Crop to the window and a margin of the background of 48 pixels.
            # Exit status 3: the window touches an edge of the output.
            "$py" -I -c '
import sys
from PIL import Image, ImageChops
im = Image.open(sys.argv[1]).convert("RGB")
bg = Image.new("RGB", im.size, im.getpixel((0, 0)))
box = ImageChops.difference(im, bg).getbbox()
m = 48
if box is None or box[0] < m or box[1] < m or box[2] > im.width - m or box[3] > im.height - m:
    sys.exit(3)
im.crop((box[0] - m, box[1] - m, box[2] + m, box[3] + m)).save(sys.argv[2], optimize=True)
' "$shot" "$root/docs/site/shots/linux-csd-$scheme.png"
            case $? in
                0) done=1 ;;
                3) ;;
                *) echo "FAIL: the crop of the picture"; exit 1 ;;
            esac
        done
        [ "$done" -eq 1 ] || { echo "FAIL: the window was not inside the output in 10 tries"; exit 1; }
        echo "wrote docs/site/shots/linux-csd-$scheme.png"
    done
fi
[ "$fail" -eq 0 ] && echo "PASS: the drawn title bar"
exit "$fail"
