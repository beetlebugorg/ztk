#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the cursors of X11 (#866): ztk runs on a private Xvfb with a
# made-up cursor theme, xdotool moves the pointer over each frame, and
# XFixesGetCursorImage (through libXfixes from Python) gives the cursor
# that the server shows.
#
#   -cursor hand2      the image of the theme: 24 by 24, all green, hot spot 3 4
#   cursor: grab       (a stylesheet; Tk has no name of the X cursor font
#                      for it) the theme has no grab: the open hand of ztk, 32 by 32
#   -cursor xterm      the theme has no text: a glyph of the cursor font
#
# Then the unit test of the X11 backend runs on the same server: each
# shape gets a cursor with no X error.
# Use: tests/x11-cursor.sh [ztk]
# Exit status: 0 passed, 1 failed, 77 when a tool is missing.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
for tool in Xvfb xdotool python3; do
    command -v "$tool" >/dev/null 2>&1 || { echo "SKIP: $tool is not on the path"; exit 77; }
done
python3 -I -c 'import ctypes.util, sys; sys.exit(0 if ctypes.util.find_library("Xfixes") else 1)' || { echo "SKIP: libXfixes is missing"; exit 77; }
[ -x "$ztk" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
tmp="$(mktemp -d /tmp/ztkx11.XXXX)"
n=90
while [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ]; do n=$((n + 1)); done
Xvfb ":$n" -screen 0 800x600x24 -nolisten tcp >"$tmp/xvfb.log" 2>&1 &
xpid=$!
zpid=""
cleanup() {
    [ -n "$zpid" ] && kill "$zpid" 2>/dev/null
    kill "$xpid" 2>/dev/null
    wait "$xpid" 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT
k=0
while [ ! -S "/tmp/.X11-unix/X$n" ] && [ "$k" -lt 50 ]; do sleep 0.1; k=$((k + 1)); done
[ -S "/tmp/.X11-unix/X$n" ] || { echo "FAIL: Xvfb has no socket"; exit 1; }

# The theme "made" with one cursor, "hand2", that inherits the theme
# "base" with no cursor of its own.
mkdir -p "$tmp/icons/made/cursors" "$tmp/icons/base"
printf '[Icon Theme]\nInherits=base\n' >"$tmp/icons/made/index.theme"
python3 -I - "$tmp/icons/made/cursors/hand2" <<'PY'
import struct, sys
w = h = 24
img = struct.pack("<9I", 36, 0xFFFD0002, 24, 1, w, h, 3, 4, 0) + struct.pack("<I", 0xFF00FF00) * (w * h)
open(sys.argv[1], "wb").write(b"Xcur" + struct.pack("<3I", 16, 0x10000, 1) + struct.pack("<3I", 0xFFFD0002, 24, 28) + img)
PY

cat >"$tmp/cursor.tcl" <<'EOF'
wm geometry . 600x200+0+0
ztk::style add {.handy { cursor: grab; }}
foreach {name c} {a hand2 b {} c xterm} {
    frame .$name -width 200 -height 200 -cursor $c
    pack .$name -side left
}
ztk::class .b add handy
after 30000 exit
EOF
export DISPLAY=":$n"
env -u WAYLAND_DISPLAY XAUTHORITY="$tmp/none" XCURSOR_PATH="$tmp/icons" XCURSOR_THEME=made XCURSOR_SIZE=24 \
    "$ztk" "$tmp/cursor.tcl" >"$tmp/out" 2>"$tmp/err" &
zpid=$!
k=0
wid=""
while [ -z "$wid" ] && [ "$k" -lt 300 ]; do wid=$(xdotool search --name '^cursor\.tcl$' 2>/dev/null | head -n 1); sleep 0.1; k=$((k + 1)); done
if [ -z "$wid" ]; then
    echo "FAIL: no window after 30 s"
    if kill -0 "$zpid" 2>/dev/null; then echo "ztk runs"; else wait "$zpid"; echo "ztk ended with $?"; fi
    for w in $(xdotool search --name . 2>/dev/null); do echo "window $w: $(xdotool getwindowname "$w" 2>/dev/null)"; done
    echo "out:"; cat "$tmp/out"; echo "err:"; cat "$tmp/err"
    exit 1
fi
echo "the window came after $k tenths of a second"
sleep 1
fail=0
for spot in "100 hand2" "300 grab" "500 xterm"; do
    set -- $spot
    xdotool mousemove --window "$wid" "$1" 100
    sleep 0.5
    python3 -I - "$2" <<'PY' || fail=1
import ctypes, ctypes.util, sys
class Image(ctypes.Structure):
    _fields_ = [("x", ctypes.c_short), ("y", ctypes.c_short), ("width", ctypes.c_ushort), ("height", ctypes.c_ushort),
                ("xhot", ctypes.c_ushort), ("yhot", ctypes.c_ushort), ("serial", ctypes.c_ulong),
                ("pixels", ctypes.POINTER(ctypes.c_ulong)), ("atom", ctypes.c_ulong), ("name", ctypes.c_char_p)]
x11 = ctypes.CDLL(ctypes.util.find_library("X11"))
xf = ctypes.CDLL(ctypes.util.find_library("Xfixes"))
x11.XOpenDisplay.restype = ctypes.c_void_p
xf.XFixesGetCursorImage.restype = ctypes.POINTER(Image)
xf.XFixesGetCursorImage.argtypes = [ctypes.c_void_p]
d = x11.XOpenDisplay(None)
im = xf.XFixesGetCursorImage(d).contents
px = [im.pixels[i] & 0xFFFFFFFF for i in range(im.width * im.height)]
name = sys.argv[1]
got = "%dx%d hot %d %d" % (im.width, im.height, im.xhot, im.yhot)
if name == "hand2":
    ok = (im.width, im.height, im.xhot, im.yhot) == (24, 24, 3, 4) and set(px) == {0xFF00FF00}
elif name == "grab":
    # The open hand of ztk at scale 1: 32 by 32, white and black, with the hot spot of the art.
    ok = (im.width, im.height) == (32, 32) and 0xFFFFFFFF in px and 0xFF000000 in px and 0xFF00FF00 not in px
else:
    # A glyph of the cursor font: no image of the theme and no hand of ztk.
    ok = (im.width, im.height) != (32, 32) and 0xFF00FF00 not in px and len(px) > 0
print(("PASS" if ok else "FAIL") + ": -cursor %s shows %s" % (name, got))
sys.exit(0 if ok else 1)
PY
done
[ -s "$tmp/err" ] && { echo "FAIL: ztk wrote to the standard error:"; cat "$tmp/err"; fail=1; }

# The unit test of the backend on the same server.
if command -v zig >/dev/null 2>&1; then
    if (cd "$root" && ZTK_X11_TEST_DISPLAY=":$n" zig build test -Dtest-filter="x11: each shape has a cursor" --summary all >"$tmp/zig" 2>&1) &&
        # Each test passed, and none skipped: a skip means no display.
        awk '/^Build Summary:/ && /tests passed$/ { split($NF == "passed" ? $(NF-2) : "", f, "/"); if (f[1] != "" && f[1] == f[2]) ok = 1 } END { exit !ok }' "$tmp/zig"; then
        echo "PASS: each shape has a cursor with no X error"
    else
        echo "FAIL: the unit test of the X11 cursors"
        grep -E '^Build Summary|error|skip|fail' "$tmp/zig" | head -20
        fail=1
    fi
fi
exit $fail
