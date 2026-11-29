#!/bin/sh
# Runs each game of docs/toys/ with its native host, docs/toys/native/toyhost.tcl,
# in `ztk --headless`, as an app of the game does: the game script with
# no change, then the host. The host gets the touch layout
# (::toyhost::touch) in a window of 800x400. The test checks that:
#
# - the game fills the window: a zoom above 1 (`wm attributes . -zoom`);
# - the d-pad, A, B, and Start are in the margins beside the game;
# - a key, and two fingers at once (the right arrow and A), reach
#   `toy_input` in order, with a press and a release each;
# - no background error happened;
# - the main script of the app of the game (docs/toys/native/NAME.tcl)
#   runs, with the keys only on a desktop.
#
#   tests/toys.sh [ztk]
#
# SPDX-License-Identifier: BSD-2-Clause
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
ztk="${1:-$root/zig-out/bin/ztk}"
[ -x "$ztk" ] || [ -x "$ztk.exe" ] || { echo "SKIP: build ztk first: zig build"; exit 77; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# A Windows ztk reads Windows paths: cygpath gives them under Git Bash.
native() { if command -v cygpath > /dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }
host="$(native "$root/docs/toys/native/toyhost.tcl")"
fail=0
for game in "$root"/docs/toys/*.tcl; do
    name="$(basename "$game" .tcl)"

    cat > "$work/$name.tcl" <<EOF
wm geometry . 800x400
update
set ::errors {}
proc bgerror {msg} { lappend ::errors \$msg }
namespace eval ::toyhost { variable touch 1 }
source {$(native "$game")}
# Each input of the host, before the game gets it.
rename toy_input ::game_input
proc toy_input {key state} { lappend ::log "\$key \$state"; ::game_input \$key \$state }
source {$host}
update
set ::log {}
focus -force .
event generate . <KeyPress-x>
event generate . <KeyRelease-x>
# A finger on the right arrow of the d-pad, and a second one on A.
set p .toyhost_pad
set a .toyhost_ab
event generate \$p <<TouchBegan>> -data 1 -x [expr {int([winfo width \$p] * 0.8)}] -y [expr {[winfo height \$p] / 2}]
event generate \$a <<TouchBegan>> -data 2 -x [expr {int([winfo width \$a] * 0.75)}] -y [expr {int([winfo height \$a] * 0.36)}]
event generate \$a <<TouchEnded>> -data 2
event generate \$p <<TouchEnded>> -data 1
update
puts "check: zoom [expr {[wm attributes . -zoom] > 1}]"
puts "check: margin [expr {[winfo x \$p] < [. cget -padx] && [winfo x \$a] + [winfo width \$a] > [winfo width .] - [. cget -padx]}]"
puts "check: input \$::log"
puts "check: errors [llength \$::errors] [lindex \$::errors 0]"
exit
EOF
    got="$(timeout 60 "$ztk" --headless "$(native "$work/$name.tcl")" 2>&1 | grep '^check: ' | tr -d '\r')"
    want="check: zoom 1
check: margin 1
check: input {b press} {b release} {right press} {a press} {a release} {right release}
check: errors 0 "
    # The main script of the app of the game, as `ztk bundle` runs it: on a
    # desktop, the keys only.
    cat > "$work/$name-main.tcl" <<EOF
source {$(native "$root/docs/toys/native/$name.tcl")}
update
puts "check: main [llength [info commands ::toyhost::start]] [winfo exists .toyhost_pad]"
exit
EOF
    got="$got
$(timeout 60 "$ztk" --headless "$(native "$work/$name-main.tcl")" 2>&1 | grep '^check: ' | tr -d '')"
    want="$want
check: main 1 0"
    if [ "$got" = "$want" ]; then
        echo "ok: $name"
    else
        echo "FAIL: $name"
        echo "$got"
        fail=1
    fi
done
exit $fail
