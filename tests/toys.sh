#!/bin/sh
# Runs each game of docs/toys/ with its native host, docs/toys/native/toyhost.tcl,
# in `ztk --headless`, as an app of the game does: the game script with
# no change, then the host. The host gets the touch layout
# (::toyhost::touch). The test checks that:
#
# - in a window of a phone in landscape (914x411 logical pixels, the
#   emulator of Android at 2400x1080 and a density of 2.625) and of
#   two tablets (1280x800 and 960x600, the screens of 2560x1600 and
#   1920x1200 at a density of 2), the game fills the window (a zoom above
#   1), and the d-pad, A and B, and Start are inside the window and beside
#   the game, with no part over the game;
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
run() { timeout 60 "$ztk" --headless "$(native "$1")" 2>&1 | grep '^check: ' | tr -d '\r'; }
fail=0
for game in "$root"/docs/toys/*.tcl; do
    name="$(basename "$game" .tcl)"
    got=""
    want=""
    for size in 914x411 1280x800 960x600; do
        cat > "$work/$name-$size.tcl" <<EOF
wm geometry . $size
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
# The game is between the paddings of .: each button is inside the
# window and in a margin.
proc layout {} {
    set W [winfo width .]
    set H [winfo height .]
    set px [. cget -padx]
    set ok 1
    foreach {w side} {.toyhost_pad left .toyhost_ab right .toyhost_start right} {
        set x0 [winfo x \$w]
        set x1 [expr {\$x0 + [winfo width \$w]}]
        set y0 [winfo y \$w]
        set y1 [expr {\$y0 + [winfo height \$w]}]
        if {\$x0 < 0 || \$y0 < 0 || \$x1 > \$W || \$y1 > \$H} {set ok "\$w outside"}
        if {\$side eq "left" && \$x1 > \$px} {set ok "\$w over the game"}
        if {\$side eq "right" && \$x0 < \$W - \$px} {set ok "\$w over the game"}
    }
    return \$ok
}
puts "check: $size zoom [expr {[wm attributes . -zoom] > 1}] layout [layout]"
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
puts "check: $size input \$::log"
puts "check: $size errors [llength \$::errors]"
if {[llength \$::errors]} {puts "check: $size error [lindex \$::errors 0]"}
exit
EOF
        got="$got$(run "$work/$name-$size.tcl")
"
        want="${want}check: $size zoom 1 layout 1
check: $size input {b press} {b release} {right press} {a press} {a release} {right release}
check: $size errors 0
"
    done
    # The main script of the app of the game, as `ztk bundle` runs it: on a
    # desktop, the keys only.
    cat > "$work/$name-main.tcl" <<EOF
source {$(native "$root/docs/toys/native/$name.tcl")}
update
puts "check: main [llength [info commands ::toyhost::start]] [winfo exists .toyhost_pad]"
exit
EOF
    got="$got$(run "$work/$name-main.tcl")"
    want="${want}check: main 1 0"
    if [ "$got" = "$want" ]; then
        echo "ok: $name"
    else
        echo "FAIL: $name"
        printf '%s\n' "$want" > "$work/want"
        printf '%s\n' "$got" > "$work/got"
        diff "$work/want" "$work/got" | sed 's/^/  /'
        fail=1
    fi
done
exit $fail
