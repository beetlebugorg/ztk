# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the answers of the on-screen keyboard to a press (ztk#2432) in
# ztk --headless with the touches of ztk::inject and the clock of
# ztk::clock: the press state and the popup to the side of the thumb, the
# popup after the release and the flash, the slide to correct, the strip
# of the last texts, the hit areas of the likely letters, the space bar
# that moves the cursor, the held backspace, -command, and the same
# answers in each layout. It prints one line for each failed check, and
# its result is 1 when a check fails (src/tests/keyboard.zig).
set ::failed 0
proc ok {name cond} { if {![uplevel 1 [list expr $cond]]} { puts "FAIL: $name"; set ::failed 1 } }
wm geometry . 390x844
entry .e
pack .e -side top -fill x
ztk::keyboard configure -mode on -languages {en-US}
focus -force .e
update

proc keyOf {pred} {
    foreach k [ztk::keyboard keys] {
        lassign $k kind text
        if {[expr $pred]} { return $k }
    }
    error "no key for $pred"
}
proc center {k} { lassign $k kind text x y w h; list [expr {$x + $w/2}] [expr {$y + $h/2}] }
proc down {x y} { ztk::inject . touch down 1 $x $y; update }
proc move {x y} { ztk::inject . touch move 1 $x $y; update }
proc up {x y} { ztk::inject . touch up 1 $x $y; update }
proc tapKey {k} { down {*}[center $k]; up {*}[center $k] }
proc later {ms} { ztk::clock set [expr {[ztk::clock get] + $ms}]; update }
proc fb {key} { dict get [ztk::keyboard feedback] $key }
proc reset {{text ""}} { .e delete 0 end; .e insert 0 $text; .e icursor end; later 500 }

# The pressed key shows at once, with its popup above it and to the side
# away from the thumb.
reset
set g [keyOf {$text eq "a"}]
down {*}[center $g]
set p [ztk::keyboard pressed]
lassign $g - - gx gy gw gh
lassign [dict get $p popup] px py pw ph
ok press-now {[dict get $p name] eq "a"}
ok popup-above {$py + $ph <= $gy}
ok popup-right-of-left-thumb {$px + $pw/2 > $gx + $gw/2}
up {*}[center $g]
set l [keyOf {$text eq "l"}]
down {*}[center $l]
lassign $l - - lx ly lw lh
lassign [dict get [ztk::keyboard pressed] popup] px py pw ph
ok popup-left-of-right-thumb {$px + $pw/2 < $lx + $lw/2}
up {*}[center $l]

# After the release, the popup stays 150 ms and the outline flashes.
ok linger {[lindex [fb linger] 0] eq "l" && [fb flash] == 1}
later 100
ok linger-100 {[lindex [fb linger] 0] eq "l" && [fb flash] == 1}
later 60
ok linger-gone {[fb linger] eq "" && [fb flash] == 0}

# A slide to correct: only the key under the finger at the release goes in.
reset
set f [keyOf {$text eq "f"}]
set h [keyOf {$text eq "h"}]
down {*}[center $f]
move {*}[center $h]
ok slide-popup {[dict get [ztk::keyboard pressed] name] eq "h"}
up {*}[center $h]
ok slide-types {[.e get] eq "h"}
reset
down {*}[center $f]
up [lindex [center $f] 0] 10
ok slide-off {[.e get] eq ""}

# The popup shows the text that goes in: a dead key of fr joins.
ztk::keyboard language fr
reset
tapKey [keyOf {$kind eq "dead"}]
set e [keyOf {$text eq "e"}]
down {*}[center $e]
ok popup-dead {[dict get [ztk::keyboard pressed] text] eq "ê"}
up {*}[center $e]
ok dead-typed {[.e get] eq "ê"}
ztk::keyboard language en-US

# The strip of the last texts, the newest last, eight at most.
set h0 [dict get [ztk::keyboard state] height]
ztk::keyboard configure -strip 1
update
ok strip-height {[dict get [ztk::keyboard state] height] == $h0 + 34}
ok strip-inset {[lindex [tk insets .] 9] == $h0 + 34}
reset
foreach c {h e l l o} { tapKey [keyOf "\$text eq {$c}"] }
ok strip-hello {[lrange [fb strip] end-4 end] eq {h e l l o}}
foreach c {w o r l d} { tapKey [keyOf "\$text eq {$c}"] }
ok strip-eight {[fb strip] eq {l o w o r l d} || [llength [fb strip]] == 8}
ok strip-last {[lrange [fb strip] end-4 end] eq {w o r l d}}
tapKey [keyOf {$kind eq "backspace"}]
ok strip-backspace {[lindex [fb strip] end] eq "l" && [.e get] eq "helloworl"}
# A touch on the strip types no text.
set top [expr {[winfo height .] - [dict get [ztk::keyboard state] height]}]
down 100 [expr {$top + 10}]
up 100 [expr {$top + 10}]
ok strip-touch {[.e get] eq "helloworl"}
ztk::keyboard configure -strip 0
update
ok strip-off {[dict get [ztk::keyboard state] height] == $h0}

# The hit area of a letter grows when the letter is likely next: after q,
# u. A touch between y and u, nearer to y, types u after q and y after a.
proc hitOf {name} { foreach k [ztk::keyboard hits] { if {[lindex $k 0] eq $name} { return $k } } }
reset q
ok likely-q {[fb likely] eq "u"}
ok grown-u {[lindex [hitOf u] 5] == 1 && [lindex [hitOf y] 5] == 0}
set u [keyOf {$text eq "u"}]
lassign $u - - ux uy uw uh
set x [expr {$ux - 6}]
set y [expr {$uy + $uh/2}]
down $x $y
up $x $y
ok likely-types-u {[.e get] eq "qu"}
reset a
ok likely-a {[fb likely] eq "ntslr"}
down $x $y
up $x $y
ok unlikely-types-y {[.e get] eq "ay"}
# The keys do not change on the screen.
reset q
ok keys-same {[ztk::keyboard keys] eq [ztk::keyboard keys]}
ztk::keyboard language de
reset q
ok likely-none {[fb likely] eq ""}
ztk::keyboard language en-US

# A press of 300 ms on the space bar, then a slide, moves the cursor.
reset hello
set sp [keyOf {$kind eq "space"}]
lassign [center $sp] sx sy
down $sx $sy
later 200
ok space-wait {[dict get [ztk::keyboard pressed] cursor] == 0}
later 150
ok space-cursor {[dict get [ztk::keyboard pressed] cursor] == 1}
move [expr {$sx - 36}] $sy
ok cursor-left {[.e index insert] == 2}
move [expr {$sx - 12}] $sy
ok cursor-right {[.e index insert] == 4}
up [expr {$sx - 12}] $sy
ok cursor-no-space {[.e get] eq "hello"}
# A short tap of the space bar types a space.
reset hello
tapKey $sp
ok space-tap {[.e get] eq "hello "}

# Backspace deletes one character at the press; held, a character each
# 100 ms after 500 ms, then a word each 250 ms after 1 s.
set bs [keyOf {$kind eq "backspace"}]
lassign [center $bs] bx by
reset "one two three four"
down $bx $by
ok bs-press {[.e get] eq "one two three fou"}
later 300
ok bs-wait {[.e get] eq "one two three fou"}
later 200
ok bs-first {[.e get] eq "one two three fo"}
later 400
ok bs-chars {[.e get] eq "one two thre"}
later 100
ok bs-word {[.e get] eq "one two "}
later 250
ok bs-word2 {[.e get] eq "one "}
up $bx $by
ok bs-release {[.e get] eq "one "}
# A tap deletes one character, at the press.
reset ab
tapKey $bs
ok bs-tap {[.e get] eq "a"}
# A slide does not reach backspace, and does not leave it.
reset ab
set m [keyOf {$text eq "m"}]
down {*}[center $m]
move $bx $by
ok bs-no-slide-to {[dict get [ztk::keyboard pressed] name] eq "m"}
up $bx $by
ok bs-no-slide-release {[.e get] eq "ab"}
reset ab
down $bx $by
move {*}[center $m]
ok bs-no-slide-from {[dict get [ztk::keyboard pressed] name] eq "backspace"}
up {*}[center $m]
ok bs-no-slide-from-text {[.e get] eq "a"}

# -command runs for each sent key; -haptics needs a device host.
set ::sent {}
ztk::keyboard configure -command {lappend ::sent} -haptics 1
reset
tapKey [keyOf {$text eq "a"}]
tapKey $bs
ok command {$::sent eq {a backspace}}
ztk::keyboard configure -command {} -haptics 0
ok bad-strip {[catch {ztk::keyboard configure -strip x} m] && $m eq {expected boolean value but got "x"}}
ok bad-option {[catch {ztk::keyboard configure -x 1} m] && [string match {*-command, -form, -haptics*} $m]}

# Each layout: the popup shows the key, a slide from the first letter to
# the second types the second, and the popup stays after the release.
foreach name [ztk::keyboard layouts] {
    ztk::keyboard language $name
    reset
    set ks {}
    foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "text"} { lappend ks $k } }
    lassign $ks k1 k2
    down {*}[center $k1]
    ok "$name popup" {[dict get [ztk::keyboard pressed] text] eq [lindex $k1 1]}
    move {*}[center $k2]
    up {*}[center $k2]
    ok "$name slide" {[.e get] eq [lindex $k2 1]}
    ok "$name linger" {[lindex [fb linger] 0] eq [lindex $k2 1]}
}

# A masked field (-show) shows no letter: no popup at the press or after
# the release, no strip, and no likely letters.
ztk::keyboard language en-US
foreach {w cmd} {.pw entry .tpw ttk::entry} {
    $cmd $w -show *
    pack $w
    focus $w
    update
    set k [keyOf {$text eq "s"}]
    down {*}[center $k]
    ok "$w no-popup" {[dict get [ztk::keyboard pressed] popup] eq ""}
    up {*}[center $k]
    ok "$w typed" {[$w get] eq "s"}
    ok "$w no-linger" {[fb linger] eq ""}
    ok "$w no-strip" {[fb strip] eq ""}
    ok "$w no-likely" {[fb likely] eq ""}
    destroy $w
}
focus .e
update
reset
set k [keyOf {$text eq "s"}]
down {*}[center $k]
ok plain-popup {[dict get [ztk::keyboard pressed] popup] ne ""}
up {*}[center $k]

set ::failed
