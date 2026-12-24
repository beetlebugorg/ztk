# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of the answers of the on-screen keyboard to a press
# (ztk#2432) for docs/commands/keyboard.md in the headless backend, with
# ztk::snapshot, the touches of ztk::inject, and the clock of ztk::clock:
# the popup on each side of the thumb, a slide to correct as an APNG, the
# strip of the last texts, the hit areas after q, the space bar that moves
# the cursor, and a held backspace as an APNG. Each picture goes to
# docs/site/shots/keyboard-NAME.png.
# Run: zig-out/bin/ztk --headless --allow file,channels tools/keyboard-feedback-shots.tcl ?OUTDIR?
set root [file dirname [file dirname [file normalize [info script]]]]
set out [expr {[llength $argv] ? [lindex $argv 0] : [file join $root docs site shots]}]
file mkdir $out

ztk::keyboard configure -mode on -languages {en-US de}
label .title -text "Message" -font {TkDefaultFont 16 bold}
entry .msg
pack .title -side top -pady 12
pack .msg -side top -fill x -padx 16 -pady 6
wm geometry . 390x480
focus -force .msg
update

proc keyOf {pred} {
    foreach k [ztk::keyboard keys] {
        lassign $k kind text
        if {[expr $pred]} { return $k }
    }
    error "no key for $pred"
}
proc letter {c} { keyOf "\$text eq {$c}" }
proc center {k} { lassign $k kind text x y w h; list [expr {$x + $w/2}] [expr {$y + $h/2}] }
# The second update paints the text that the timed keys changed.
proc later {ms} { ztk::clock set [expr {[ztk::clock get] + $ms}]; update; update }
proc down {x y} { ztk::inject . touch down 1 $x $y; update }
proc move {x y} { ztk::inject . touch move 1 $x $y; update }
proc up {x y} { ztk::inject . touch up 1 $x $y; update }
proc tap {k} { down {*}[center $k]; up {*}[center $k]; later 200 }
proc text {t} { .msg delete 0 end; .msg insert 0 $t; .msg icursor end; later 200 }

# The picture of `.`, a short phone window with the field above the
# keys, as a photo.
proc grab {} {
    image create photo -data [ztk::snapshot .]
}
proc save {img name} {
    global out
    $img write [file join $out keyboard-$name.png] -format png
    image delete $img
    puts keyboard-$name.png
}
proc shot {name} { save [grab] $name }

# The chunks of a PNG file: a list of type and data.
proc chunks {data} {
    set pos 8
    set res {}
    while {$pos < [string length $data]} {
        binary scan $data @${pos}Ia4 len type
        lappend res $type [string range $data [expr {$pos + 8}] [expr {$pos + 7 + $len}]]
        incr pos [expr {12 + $len}]
    }
    return $res
}
proc chunk {type data} {
    binary format Ia4a*I [string length $data] $type $data [zlib crc32 $type$data]
}
# Joins the photos of a list of photo and delay in milliseconds into an
# APNG, and deletes the photos.
proc apng {name frames} {
    global out
    set apng [binary format H* 89504e470d0a1a0a]
    set seq 0
    set n 0
    foreach {img delay} $frames {
        set idat {}
        foreach {type data} [chunks [$img data -format png]] {
            switch $type {
                IHDR {
                    binary scan $data II w h
                    if {$n == 0} {
                        append apng [chunk IHDR $data]
                        append apng [chunk acTL [binary format II [expr {[llength $frames] / 2}] 0]]
                    }
                }
                IDAT { append idat $data }
            }
        }
        append apng [chunk fcTL [binary format IIIIIttcc $seq $w $h 0 0 $delay 1000 0 0]]
        incr seq
        if {$n == 0} {
            append apng [chunk IDAT $idat]
        } else {
            append apng [chunk fdAT [binary format I $seq]$idat]
            incr seq
        }
        incr n
        image delete $img
    }
    append apng [chunk IEND ""]
    set f [open [file join $out keyboard-$name.png] wb]
    puts -nonewline $f $apng
    close $f
    puts keyboard-$name.png
}

# The popup of a key of the left thumb, to the right, and of the right
# thumb, to the left.
foreach {c side} {s left o right} {
    text ""
    set k [letter $c]
    down {*}[center $k]
    shot popup-$side-light
    up {*}[center $k]
    later 200
}

# A slide to correct: the finger lands on f, slides to g, and releases;
# the popup of g stays and fades, and the outline of g flashes.
text "Hi Ma"
set f [letter f]
set g [letter g]
lassign [center $f] fx fy
lassign [center $g] gx gy
set frames {}
down $fx $fy
lappend frames [grab] 700
move [expr {($fx + $gx) / 2}] $fy
lappend frames [grab] 300
move $gx $gy
lappend frames [grab] 700
up $gx $gy
lappend frames [grab] 50
later 50
lappend frames [grab] 50
later 50
lappend frames [grab] 50
later 60
lappend frames [grab] 1500
apng slide-light $frames

# The strip of the last texts over the keys.
ztk::keyboard configure -strip 1
text ""
# The strip starts empty when the keyboard shows.
focus .
update
focus -force .msg
update
foreach c [split "see you" ""] {
    if {$c eq " "} { tap [keyOf {$kind eq "space"}] } else { tap [letter $c] }
}
set k [letter t]
down {*}[center $k]
shot strip-light
up {*}[center $k]
later 200
ztk::style scheme dark
update
shot strip-dark
ztk::style scheme light
ztk::keyboard configure -strip 0
update

# The hit areas after q: the area of u is larger. Each area has an
# outline, and the area of u is red.
text "q"
set img [grab]
foreach hit [ztk::keyboard hits] {
    lassign $hit name x y w h grown
    set color [expr {$grown ? "#d00000" : "#2060c0"}]
    set x2 [expr {$x + $w}]
    set y2 [expr {$y + $h}]
    $img put $color -to $x $y $x2 [expr {$y + 2}]
    $img put $color -to $x [expr {$y2 - 2}] $x2 $y2
    $img put $color -to $x $y [expr {$x + 2}] $y2
    $img put $color -to [expr {$x2 - 2}] $y $x2 $y2
}
save $img hits-light

# The space bar held for 300 ms, then a slide to the left moves the
# cursor.
text "see you soon"
set sp [keyOf {$kind eq "space"}]
lassign [center $sp] sx sy
down $sx $sy
later 350
move [expr {$sx - 48}] $sy
shot cursor-light
up [expr {$sx - 48}] $sy
later 200

# A held backspace: characters from 500 ms, words from 1 s.
text "see you soon again"
set bs [keyOf {$kind eq "backspace"}]
lassign [center $bs] bx by
set frames {}
down $bx $by
lappend frames [grab] 500
foreach step {500 100 100 100 100 100 250 250} {
    later $step
    lappend frames [grab] [expr {$step == 250 ? 500 : 200}]
}
up $bx $by
later 200
lappend frames [grab] 1500
apng backspace-light $frames
exit
