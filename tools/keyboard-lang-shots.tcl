# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of the layouts of the on-screen keyboard with a
# script of their own for docs/commands/keyboard.md (ztk#2431), in the
# window of the system with ztk::snapshot: hi (Devanagari), ko with a
# hangul syllable that composes, and zh and ja with a reading and its row
# of candidates. The built-in faces of the headless backend have no
# Devanagari, hangul, or kanji, so the pictures come from a window on
# Windows, whose fonts draw these scripts. Each picture goes to
# docs/site/shots/keyboard-NAME-light.png.
# Run on Windows: zig-out/bin/ztk --allow file,channels tools/keyboard-lang-shots.tcl ?OUTDIR?
set root [file dirname [file dirname [file normalize [info script]]]]
set out [expr {[llength $argv] ? [lindex $argv 0] : [file join $root docs site shots]}]
file mkdir $out

ztk::keyboard configure -mode on -languages {en-US de}
wm geometry . 390x844
entry .name -font {TkDefaultFont 18}
place .name -x 16 -y 24 -width 358
focus -force .name
update

proc center {k} { lassign $k kind text x y w h; list [expr {$x + $w/2}] [expr {$y + $h/2}] }
proc tapText {t} {
    foreach k [ztk::keyboard keys] {
        if {[lindex $k 0] eq "text" && [lindex $k 1] eq $t} {
            ztk::inject . touch down 1 {*}[center $k]
            ztk::inject . touch up 1 {*}[center $k]
            update
            return
        }
    }
    error "no key $t"
}
# The popup and the flash of the last release end after 150 ms.
proc settle {} {
    if {[catch {ztk::clock set [expr {[ztk::clock get] + 200}]}]} {
        after 250 {set ::settled 1}
        vwait ::settled
    }
    update
}
proc shot {name} {
    global out
    # The field just above the layer, in the picture.
    set top [expr {[winfo height .] - [dict get [ztk::keyboard state] height]}]
    place .name -x 16 -y [expr {$top - 64}] -width [expr {[winfo width .] - 32}]
    settle
    image create photo ::kbimg -data [ztk::snapshot .]
    set w [image width ::kbimg]
    set h [image height ::kbimg]
    # The picture has the pixels of the screen: a scale above 1 makes it
    # larger than the window.
    set k [expr {double($w) / [winfo width .]}]
    set y0 [expr {max(0, $h - int(([dict get [ztk::keyboard state] height] + 90) * $k))}]
    image create photo ::crop
    ::crop copy ::kbimg -from 0 $y0 $w $h
    ::crop write [file join $out keyboard-$name-light.png] -format png
    image delete ::crop ::kbimg
    puts keyboard-$name-light.png
}
proc lang {name keys} {
    ztk::keyboard language $name
    ztk::keyboard level base
    .name delete 0 end
    update
    foreach k $keys { tapText $k }
    puts "$name: [.name get]"
    shot $name
}

ztk::style scheme light
lang hi {न म}
lang ko {ㅎ ㅏ ㄴ ㄱ ㅜ ㄱ}
lang zh {z h o n g}
lang ja {n i h o n g o}
exit
