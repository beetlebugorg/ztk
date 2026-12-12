#!/bin/sh
# Runs each game of docs/toys/ in `ztk --headless`, as an app of the game
# does: the game script with no change, then its native host,
# docs/toys/native/toyhost.tcl. Skate Pond runs on ztk::game and has no
# host: its loop, its keys, its saves, and its fit come from ztk::game.
# Each game gets the touch layout (::toyhost::touch, or toy(touch) for
# Skate Pond). Each game reads touch on its own canvas (toy(direct)), so
# the test checks that:
#
# - in a window of a phone in landscape (914x411 logical pixels, the
#   emulator of Android at 2400x1080 and a density of 2.625) and of
#   two tablets (1280x800 and 960x600, the screens of 2560x1600 and
#   1920x1200 at a density of 2), the host sets toy(touch), shows no
#   touch buttons, and makes the game fill the window: a zoom above 1,
#   and the game as wide or as high as the window;
# - Skate Pond, the game that plays upright, also fills a phone and a
#   tablet in portrait (411x914 and 800x1280) with its side panel under
#   the pond;
# - a key reaches `toy_input` with a press and a release (for Skate Pond,
#   through its action of ztk::game in the next step);
# - each gesture of each game, sent with `event generate` of the pointer
#   events on its canvas, reaches the state of the game that it is for
#   (docs/toys.md has the table of the gestures);
# - the endless run of Lamplighter: a bot that taps at the taps of the
#   generator passes 4,000 pixels on three seeds, a run with no tap ends
#   in the water of the first gap, and the count of canvas items stays
#   under 320;
# - each shipped level of the generators (docs/toys.md) passes its solver
#   or its bot again, its theme passes the rules of contrast, the eight
#   ponds of New set of Skate Pond pass the solver, and a tap on a card
#   of the picker plays its level;
# - no background error happened;
# - the main script of the app of the game (docs/toys/native/NAME.tcl)
#   runs, with the keys only on a desktop, and the main script of Skate
#   Pond runs the loop of ztk::game with no host.
#
#   tests/toys.sh [ztk]
#
# Copyright (c) 2026 Jeremy Collins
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
# Each run starts with no saved state: toy.save, and the saves of
# ztk::game, which the program keeps in $XDG_DATA_HOME/NAME (ztk#2334).
run() { rm -rf "$work/toy.save" "$work/game-saves" "$work/data"; (cd "$work" && XDG_DATA_HOME="$work/data" timeout "${LONG:+1800}${LONG:-300}" "$ztk" --headless "$(native "$1")") 2>&1 | grep '^check: ' | tr -d '\r'; }
fail=0

# A tap and a drag on the canvas c, in its own pixels.
common='
proc tapAt {c x y} {
    update idletasks
    event generate $c <ButtonPress-1> -x [expr {int($x)}] -y [expr {int($y)}]
    event generate $c <ButtonRelease-1> -x [expr {int($x)}] -y [expr {int($y)}]
}
proc dragAt {c x0 y0 x1 y1} {
    update idletasks
    event generate $c <ButtonPress-1> -x $x0 -y $y0
    for {set i 1} {$i <= 6} {incr i} {
        event generate $c <B1-Motion> -x [expr {$x0 + ($x1 - $x0) * $i / 6}] -y [expr {$y0 + ($y1 - $y0) * $i / 6}]
    }
    event generate $c <ButtonRelease-1> -x $x1 -y $y1
}
proc stop {} { foreach id [after info] { after cancel $id }; catch {ztk::game pause} }
'
# The gestures of each game, as Tcl that prints "check: SIZE NAME VALUE"
# lines, and the lines that the test wants.
gestures_lamplighter='
stop
set c .nb.s0
puts "check: $size title [set g(pick)]"
tapAt $c 400 120
tapAt $c 400 120
puts "check: $size tap-right-third-picks-run [set g(pick)]"
tapAt $c 236 120
puts "check: $size tap-middle-starts-run [set g(state)]"
runStep
tapAt $c 236 120
runStep; runStep
puts "check: $size tap-jumps [expr {$h(vy) < 0}]"
tapAt $c 460 16
puts "check: $size tap-pause [set g(paused)]"
tapAt $c 300 120
puts "check: $size tap-play-on [set g(paused)]"
tapAt $c 460 16
tapAt $c 60 120
puts "check: $size tap-left-of-pause-is-title [set g(state)]"
tapAt $c 60 120
puts "check: $size tap-left-third-picks [set g(pick)]"
tapAt $c 400 120
puts "check: $size tap-right-third-picks [set g(pick)]"
if {$size eq "914x411"} {
    # The endless run: the bot taps at the taps of the generator.
    set out {}
    foreach seed {1 2 3} {
        set toy(seed) $seed
        runStart
        set most 0
        while {$g(state) eq "run" && $h(x) < 4000} {
            if {[llength $run(taps)] && $h(x) >= [lindex $run(taps) 0] - 1} { set run(press) 1; set run(taps) [lrange $run(taps) 1 end] }
            runStep
            set most [expr {max($most, [llength [$c find all]])}]
        }
        lappend out "[set g(state)] [expr {$h(x) >= 4000}] [expr {$most < 320}]"
    }
    puts "check: $size bot-seeds-1-2-3 $out"
    set toy(seed) 1
    runStart
    while {$g(state) eq "run"} runStep
    puts "check: $size no-tap-ends [set g(state)] [expr {[$c itemcget msg -text] eq "The flame went out"}] [expr {$h(x) < 600}]"
    # A seed gives the same street.
    runStart; set a $run(pieces)
    runStart; puts "check: $size seed-repeats [expr {$a eq $run(pieces)}]"
    # Lantern Lane by touch: the hero walks, and one tap jumps onto the step.
    set g(pick) continue; title; tapAt $c 236 120
    set f 0; set tapped 0
    while {$g(state) eq "play" && $f < 3000} {
        if {$g(scene) == 1 && $h(x) >= 150 && !$tapped} { tapAt .nb.s1 200 150; set tapped 1 }
        if {$g(freeze) > 0} { incr g(freeze) -1 } else step
        incr f
    }
    puts "check: $size level-1-by-taps [set g(state)] auto [set g(auto)]"
    start 0
    set f 0
    while {$g(state) eq "play" && $f < 9000} { if {$g(freeze) > 0} { incr g(freeze) -1 } else step; incr f }
    puts "check: $size level-1-no-tap [set g(state)]"
}
'
want_lamplighter='title continue
tap-right-third-picks-run run
tap-middle-starts-run run
tap-jumps 1
tap-pause 1
tap-play-on 0
tap-left-of-pause-is-title title
tap-left-third-picks levels
tap-right-third-picks run'
want_lamplighter_big='bot-seeds-1-2-3 {run 1 1} {run 1 1} {run 1 1}
no-tap-ends runover 1 1
seed-repeats 1
level-1-by-taps clear auto 1
level-1-no-tap night'
gestures_skatepond='
stop
proc settle {} { while {$::sk(t) < 1 || [llength $::sk(route)] || $::sk(queue) ne ""} { tick; stop } }
proc at {x y} { list [expr {($x + 0.5) * $::T}] [expr {($y + 0.5) * $::T}] }
puts "check: $size tall [expr {[dict get [pack info .c] -side] eq "top"}]"
tapAt .c {*}[at 6 4]
puts "check: $size tap-middle-starts [set g(state)] [set g(level)]"
# First Ice: a tap on the flag skates there in two pushes.
tapAt .c {*}[at 9 7]
puts "check: $size tap-square-route [set sk(route)] [llength [.c find withtag aim]]"
settle
puts "check: $size route-reaches-flag [set g(state)] [set g(moves)]"
tapAt .c {*}[at 6 4]
puts "check: $size tap-next [set g(state)] [set g(level)]"
start 0
# A tap near a square where the skater stops goes there.
tapAt .c [expr {8.9 * $T}] [expr {1.5 * $T}]
puts "check: $size tap-snaps [set sk(route)]"
settle
# A tap with no way gives a cross and no move.
start 0
tapAt .c {*}[at 5 4]
puts "check: $size tap-no-way [llength [set sk(route)]] [llength [.c find withtag aim]] [set g(moves)]"
dragAt .c 100 100 150 104
settle
puts "check: $size swipe-right [set sk(x)],[set sk(y)]"
dragAt .c 150 104 100 104
settle
puts "check: $size swipe-left [set sk(x)],[set sk(y)]"
event generate .side.act.undo <ButtonPress-1>
puts "check: $size undo-label [set sk(x)],[set sk(y)] [set g(moves)]"
event generate .side.act.again <ButtonPress-1>
puts "check: $size restart-label [set sk(x)],[set sk(y)] [set g(moves)]"
# A Plank: pick up the plank, slide down to the snow, and tap the water.
start 3
dragAt .c 100 100 150 100
settle
dragAt .c 150 100 150 160
settle
tapAt .c {*}[at 8 4]
puts "check: $size tap-water-lays-plank [tile 8 4] [llength $bag]"
'
want_skatepond='tap-middle-starts play 0
tap-square-route down right 1
route-reaches-flag clear 2
tap-next play 1
tap-snaps right
tap-no-way 0 2 0
swipe-right 9,1
swipe-left 1,1
undo-label 9,1 1
restart-label 1,1 0
tap-water-lays-plank . 0'
gestures_tinmoon='
stop
tapAt .c 210 120
puts "check: $size tap-middle-starts [set g(state)]"
set h0 $heat
dragAt .c 200 180 200 120
puts "check: $size drag-up-heats [expr {$heat - $h0 > 0.4}]"
set h0 $heat
dragAt .c 200 120 200 170
puts "check: $size drag-down-cools [expr {$h0 - $heat > 0.3}]"
tapAt .c 405 16
puts "check: $size tap-pause [set g(paused)]"
tapAt .c 200 120
puts "check: $size tap-play-on [set g(paused)]"
crash
tapAt .c 210 120
puts "check: $size tap-after-crash [set g(state)]"
'
want_tinmoon='tap-middle-starts play
drag-up-heats 1
drag-down-cools 1
tap-pause 1
tap-play-on 0
tap-after-crash play'

# The shipped levels of the generators: each one passes its solver or
# its bot again, and its theme passes the rules of contrast. A tap on a
# card of the picker plays its level.
levels_skatepond='
set bad {}
for {set n [llength $levels]} {$n < [count]} {incr n} {
    lassign [levelData $n] name par rows mods theme
    set sol [gen::solve $rows $mods]
    if {$sol eq "none" || [gen::moves $sol] > $par || ![themeOk $theme]} { lappend bad $n }
}
puts "check: levels [expr {[count] >= 50}] bad {$bad}"
newSet
set bad {}
for {set n [expr {[count] - 8}]} {$n < [count]} {incr n} {
    lassign [levelData $n] name par rows mods theme
    set sol [gen::solve $rows $mods]
    if {$sol eq "none" || [gen::moves $sol] > $par} { lappend bad $n }
}
puts "check: new-set [llength $extra] bad {$bad}"
set toy(touch) 1
picker 0
tapAt .c 170 50
puts "check: tap-card-plays [set g(state)] [set g(level)]"
'
want_levels_skatepond='check: levels 1 bad {}
check: new-set 8 bad {}
check: tap-card-plays play 2'
levels_lamplighter='
set bad {}; set most 0
for {set n 5} {$n < [count]} {incr n} {
    playLevel $n
    set f 0
    while {$g(state) eq "run" && $f < 20000} {
        if {[llength $run(taps)] && $h(x) >= [lindex $run(taps) 0] - 1} { set run(press) 1; set run(taps) [lrange $run(taps) 1 end] }
        runStep; incr f
        if {$f % 50 == 0} { set most [expr {max($most, [llength [.nb.s0 find all]])}] }
    }
    if {$g(state) ne "streetclear" || $g(dark) > 0.8 || ![themeOk [levelTheme $n]]} { lappend bad $n }
}
puts "check: levels [expr {[count] >= 30}] bad {$bad} items [expr {$most < 320}]"
set toy(touch) 1
picker 0
tapAt .nb.s0 150 40
puts "check: tap-card-plays [set g(state)] [set g(level)]"
'
want_levels_lamplighter='check: levels 1 bad {} items 1
check: tap-card-plays play 1'
levels_tinmoon='
set bad {}
for {set n [llength $levels]} {$n < [count]} {incr n} {
    lassign [levelData $n] cur mods theme
    if {[lindex [gen::flyPlan [lindex [skyOf $n] 5]] 0] ne "pad" || ![themeOk $theme]} { lappend bad $n }
}
puts "check: levels [expr {[count] >= 30}] bad {$bad}"
set toy(touch) 1
picker 0
tapAt .c 130 40
puts "check: tap-card-plays [set g(state)] [set g(level)]"
'
want_levels_tinmoon='check: levels 1 bad {}
check: tap-card-plays play 1'

for game in "$root"/docs/toys/*.tcl; do
    name="$(basename "$game" .tcl)"
    got=""
    want=""
    sizes="914x411 1280x800 960x600"
    [ "$name" = skatepond ] && sizes="$sizes 411x914 800x1280"
    eval "gest=\$gestures_$name"
    eval "gwant=\$want_$name"
    # Skate Pond has no host: the test gives it toy(touch), and a step of
    # its loop reads the key.
    pre="namespace eval ::toyhost { variable touch 1 }"
    hostsrc="source {$host}"
    gstep=""
    if [ "$name" = skatepond ]; then
        pre="set ::toy(touch) 1"
        hostsrc=""
        gstep="ztk::game step"
    fi
    for size in $sizes; do
        w=${size%x*}; h=${size#*x}
        tall=0; [ "$h" -gt "$w" ] && tall=1
        cat > "$work/$name-$size.tcl" <<EOF
wm geometry . $size
update
set ::errors {}
proc bgerror {msg} { lappend ::errors \$msg }
$pre
source {$(native "$game")}
# Each input of the host, before the game gets it.
rename toy_input ::game_input
proc toy_input {key state} { lappend ::log "\$key \$state"; ::game_input \$key \$state }
$hostsrc
update
after 200 {set ::settled 1}
vwait ::settled
update
set size $size
# The game fills the window: as wide or as high as it, less 4 pixels.
set ::test_w [winfo width .]; set ::test_h [winfo height .]
set ::test_fills [expr {\$::test_w - 2 * [. cget -padx] >= \$::test_w - 4 || \$::test_h - 2 * [. cget -pady] >= \$::test_h - 4}]
puts "check: $size touch \$toy(touch) pad [winfo exists .toyhost_pad] fills \$::test_fills zoom [expr {[wm attributes . -zoom] > 1}]"
set ::log {}
focus -force .
event generate . <KeyPress-x>
event generate . <KeyRelease-x>
update
$gstep
puts "check: $size input \$::log"
$common
$gest
puts "check: $size errors [llength \$::errors]"
if {[llength \$::errors]} {puts "check: $size error [lindex \$::errors 0]"}
exit
EOF
        got="$got$(run "$work/$name-$size.tcl")
"
        want="${want}check: $size touch 1 pad 0 fills 1 zoom 1
check: $size input {b press} {b release}
"
        [ "$name" = skatepond ] && want="${want}check: $size tall $tall
"
        want="$want$(printf '%s\n' "$gwant" | sed "s/^/check: $size /")
"
        if [ "$name" = lamplighter ] && [ "$size" = 914x411 ]; then
            want="$want$(printf '%s\n' "$want_lamplighter_big" | sed "s/^/check: $size /")
"
        fi
        want="${want}check: $size errors 0
"
    done
    eval "lv=\$levels_$name"
    eval "lvwant=\$want_levels_$name"
    cat > "$work/$name-levels.tcl" <<EOF
set ::errors {}
proc bgerror {msg} { lappend ::errors \$msg }
source {$(native "$game")}
$common
stop
$lv
puts "check: levels-errors [llength \$::errors]"
exit
EOF
    got="$got$(LONG=1 run "$work/$name-levels.tcl")
"
    want="$want$lvwant
check: levels-errors 0
"
    # The main script of the app of the game, as `ztk bundle` runs it: on a
    # desktop, the keys only.
    cat > "$work/$name-main.tcl" <<EOF
source {$(native "$root/docs/toys/native/$name.tcl")}
update
puts "check: main [llength [info commands ::toyhost::start]] [winfo exists .toyhost_pad] \$toy(touch) [dict get [ztk::game info] running]"
exit
EOF
    got="$got$(run "$work/$name-main.tcl")"
    if [ "$name" = skatepond ]; then
        want="${want}check: main 0 0 0 1"
    else
        want="${want}check: main 1 0 0 0"
    fi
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
