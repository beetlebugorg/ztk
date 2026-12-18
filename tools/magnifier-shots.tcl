# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of the magnifier for docs/platforms/phones.md
# (ztk#2443) in the headless backend, with ztk::snapshot and the touches
# of ztk::inject, in a window of the size of a phone: the magnifier above
# the finger on an entry, on a text during a drag, below the finger near
# the top of the window, and the handles of a selection that a finger
# made. Last it joins the frames of one long press, a drag, and the lift
# into an APNG. Each picture goes to docs/site/shots/magnifier-NAME.png.
# Run: zig-out/bin/ztk --headless --scale 2 --allow file,channels,event tools/magnifier-shots.tcl ?OUTDIR? ?SUFFIX?
# With --scale 1 and the suffix -1x, it makes the pictures at a scale of 1:
# magnifier-NAME-1x.png.
set root [file dirname [file dirname [file normalize [info script]]]]
set out [expr {[llength $argv] ? [lindex $argv 0] : [file join $root docs site shots]}]
set sfx [lindex $argv 1]
file mkdir $out

# The keyboard of the screen stays out of the pictures.
ztk::keyboard configure -mode off
wm geometry . 390x844
label .title -text "Notes" -font {TkDefaultFont 16 bold}
entry .e
text .t -height 6 -wrap word -font TkTextFont
pack .title -side top -pady {110 16}
pack .e -side top -fill x -padx 16 -pady 6
pack .t -side top -fill x -padx 16 -pady 6
.e insert 0 "Pack the tent and the stove"
.t insert end "Leave at seven. The trail starts at the lake and climbs for two hours to the ridge.\n\nBring water for the day and a warm layer for the top."

# Waits MS milliseconds of the real clock with the event loop running.
proc pause {ms} {
    after $ms {set ::pause 1}
    vwait ::pause
}
# The point in . of the index I of the widget W: the left edge of the
# character, and the middle of its line.
proc at {w i} {
    lassign [$w bbox $i] x y bw bh
    list [expr {$x + [winfo rootx $w] - [winfo rootx .]}] [expr {$y + [winfo rooty $w] - [winfo rooty .] + $bh / 2}]
}
proc down {xy} { ztk::inject . touch down 1 {*}$xy; update }
proc move {xy} { ztk::inject . touch move 1 {*}$xy; update }
proc up {xy} { ztk::inject . touch up 1 {*}$xy; update }
# A long press: the magnifier shows after 500 ms.
proc press {xy} { down $xy; pause 650 }

# The picture of `.` from Y0 to Y1 in the units of the window, as a PNG.
proc shot {name y0 y1} {
    global out sfx
    image create photo ::img -data [ztk::snapshot .]
    set s [expr {double([image width ::img]) / [winfo width .]}]
    image create photo ::crop
    ::crop copy ::img -from 0 [expr {max(0, round($y0 * $s))}] [image width ::img] [expr {min(round($y1 * $s), [image height ::img])}]
    ::crop write [file join $out magnifier-$name$sfx.png] -format png
    image delete ::crop ::img
    puts magnifier-$name$sfx.png
}
proc setup {scheme} {
    ztk::style scheme $scheme
    .e selection clear
    .t tag remove sel 1.0 end
    focus -force .title
    update
}
# The rows of the entry and the text, with room for the magnifier above.
proc rows {} {
    list [expr {[winfo y .e] - 135}] [expr {[winfo y .t] + [winfo height .t] + 12}]
}

foreach scheme {light dark} {
    # 1. The magnifier above the finger on an entry.
    setup $scheme
    set p [at .e 9]
    press $p
    move [list [expr {[lindex $p 0] + 6}] [lindex $p 1]]
    shot entry-$scheme {*}[rows]
    up $p

    # 2. The magnifier on a text during a drag.
    setup $scheme
    set a [at .t 1.20]
    set b [at .t 1.48]
    press $a
    foreach f {0.25 0.5 0.75 1.0} {
        move [list [expr {[lindex $a 0] + ([lindex $b 0] - [lindex $a 0]) * $f}] [lindex $a 1]]
        pause 16
    }
    shot text-$scheme {*}[rows]
    up $b

    # 4. The handles of a selection after a finger leaves the text.
    setup $scheme
    set p [at .t 1.20]
    down $p
    up $p
    .t tag add sel 1.20 1.39
    update
    shot handles-$scheme [expr {[winfo y .t] - 12}] [expr {[winfo y .t] + [winfo height .t] + 12}]
}

# 3. Near the top of the window the magnifier shows below the finger.
pack forget .title
setup light
set p [at .e 9]
press $p
shot top-light 0 [expr {[winfo y .e] + [winfo height .e] + 120}]
up $p
pack .title -side top -pady {110 16} -before .e

# 5. One long press, a drag, and the lift, joined into an APNG.
setup light
set frames {}
set n 0
proc grab {} {
    global out frames n sfx
    incr n
    shot apng-$n {*}[rows]
    lappend frames [file join $out magnifier-apng-$n$sfx.png]
}
set a [at .e 5]
set b [at .e 22]
down $a
grab
pause 650
grab
foreach f {0.25 0.5 0.75 1.0} {
    move [list [expr {[lindex $a 0] + ([lindex $b 0] - [lindex $a 0]) * $f}] [lindex $a 1]]
    pause 16
    grab
}
up $b
grab

# The chunks of a PNG file: a list of type and data.
proc chunks {file} {
    set f [open $file rb]
    set d [read $f]
    close $f
    set pos 8
    set res {}
    while {$pos < [string length $d]} {
        binary scan $d @${pos}Ia4 len type
        lappend res $type [string range $d [expr {$pos + 8}] [expr {$pos + 7 + $len}]]
        incr pos [expr {12 + $len}]
    }
    return $res
}
proc chunk {type data} {
    binary format Ia4a*I [string length $data] $type $data [zlib crc32 $type$data]
}
set apng [binary format H* 89504e470d0a1a0a]
set seq 0
set i 0
foreach file $frames {
    set idat {}
    foreach {type data} [chunks $file] {
        switch $type {
            IHDR {
                binary scan $data II w h
                if {$i == 0} {
                    append apng [chunk IHDR $data]
                    append apng [chunk acTL [binary format II [llength $frames] 0]]
                }
            }
            IDAT { append idat $data }
        }
    }
    # 500 ms a frame, and 1500 ms on the first and the last.
    set delay [expr {$i == 0 || $i == [llength $frames] - 1 ? 1500 : 500}]
    append apng [chunk fcTL [binary format IIIIIttcc $seq $w $h 0 0 $delay 1000 0 0]]
    incr seq
    if {$i == 0} {
        append apng [chunk IDAT $idat]
    } else {
        append apng [chunk fdAT [binary format I $seq]$idat]
        incr seq
    }
    incr i
    file delete $file
}
append apng [chunk IEND ""]
set f [open [file join $out magnifier-drag-light$sfx.png] wb]
puts -nonewline $f $apng
close $f
puts magnifier-drag-light$sfx.png
exit
