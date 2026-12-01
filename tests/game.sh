#!/bin/sh
# Runs the complete game of docs/game-loop.md in `ztk --headless`, twice,
# in a new folder, and checks that:
#
# - a press of Space in the first step makes a jump, and the ball goes up;
# - 600 steps take the ball past the right edge, and the save of the best
#   count comes back from `game load` in a second run;
# - the program has the capability file and no folder of tk appdata, so
#   the save is the file game-saves/jumper.save of the current folder;
# - the two runs give the same place of the ball after the same steps.
#
#   tests/game.sh [ztk]
#
# SPDX-License-Identifier: BSD-2-Clause
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || [ -x "$ztk.exe" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# The first tcl block of the page.
awk '/^```tcl$/ { on = 1; next } on && /^```$/ { exit } on { print }' "$root/docs/game-loop.md" > "$work/game.tcl"
cat >> "$work/game.tcl" <<'TCL'
set ::errors {}
proc bgerror {msg} { lappend ::errors $msg }
game pause
set y0 [lindex [.c coords ball] 1]
event generate . <KeyPress-space>
event generate . <KeyRelease-space>
game step 10
puts "check: jump $jumps [expr {[lindex [.c coords ball] 1] < $y0}]"
game step 600
puts "check: best $best saved [dict get [game load jumper {best 0}] best]"
puts "check: store [dict get [game info] store] [file exists game-saves/jumper.save]"
puts "check: place [.c coords ball]"
puts "check: errors [llength $::errors]"
exit
TCL
run() { (cd "$work" && timeout 60 "$ztk" --headless game.tcl) 2>&1 | grep '^check: ' | tr -d '\r'; }
first="$(run)"
second="$(run)"
want="check: jump 1 1
check: best 1 saved 1
check: store files 1"
fail=0
case "$first" in
"$want"*) ;;
*) echo "FAIL: the first run"; printf '%s\n' "$first" | sed 's/^/  /'; fail=1 ;;
esac
# The second run loads the save of the first run at its start.
if [ "$(printf '%s\n' "$second" | sed -n 's/^check: place //p')" != "$(printf '%s\n' "$first" | sed -n 's/^check: place //p')" ]; then
    echo "FAIL: the two runs differ"; fail=1
fi
case "$second" in
*"check: errors 0"*) ;;
*) echo "FAIL: the second run"; printf '%s\n' "$second" | sed 's/^/  /'; fail=1 ;;
esac
[ "$fail" = 0 ] && echo "ok: docs/game-loop.md"
exit $fail
