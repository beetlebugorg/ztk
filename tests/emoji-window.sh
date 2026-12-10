#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Compares a label with color emoji in a window and in ztk --headless
# (ztk#773): the same width and the same pixels. In a window of macOS the
# program has Core Text, and the faces of the package (Inter) still need
# the emoji face of the built-in text path. Both runs draw with the CPU
# renderer through ztk::snapshot at scale 2, on a fixed background.
# Skips where no window opens (no display) or the system has no emoji font.
# Use: tests/emoji-window.sh [ztk]
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cat > "$work/emoji.tcl" <<'TCL'
label .l -text "🌧️☀️⚽🎂W" -font {Inter 40} -background white -foreground black
pack .l
update
after 300 {
    set f [open [lindex $argv 0] wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .l]]
    close $f
    puts "width [winfo reqwidth .l]"
    exit
}
TCL
"$ztk" --headless --scale 2 --allow file,channels "$work/emoji.tcl" "$work/headless.png" > "$work/headless.txt" 2>&1
if ! "$ztk" --allow file,channels "$work/emoji.tcl" "$work/window.png" > "$work/window.txt" 2>&1 || [ ! -s "$work/window.png" ]; then
    echo "SKIP: no window here"
    exit 0
fi
hw=$(grep '^width ' "$work/headless.txt")
ww=$(grep '^width ' "$work/window.txt")
# The width of W alone is about 53 px at this size; with the four emoji
# each as a box of the missing glyph, the label was 35 px per emoji.
if [ "$hw" != "$ww" ]; then
    echo "FAIL: the label is $ww in a window and $hw headless"
    exit 1
fi
if ! cmp -s "$work/headless.png" "$work/window.png"; then
    echo "FAIL: the pixels of the label differ in a window and headless"
    exit 1
fi
echo "ok: the emoji label has the same $ww and the same pixels in a window and headless"
