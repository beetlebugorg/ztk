# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of the on-screen keyboard for docs/commands/keyboard.md
# (ztk#2429) in the headless backend, with ztk::snapshot: the four forms
# (phone and tablet, each in portrait and landscape), the split tablet, the
# pages 123 and #+=, the keys of an email field, and the answers of the
# keys to a touch of ztk::inject (the popup of a letter, the variants of a
# long press, the three states of shift, a pressed special key). Last it
# joins the frames of one word typed key by key into an APNG. Each picture
# goes to docs/site/shots/keyboard-NAME.png.
# Run: zig-out/bin/ztk --headless --allow file,channels tools/keyboard-shots.tcl ?OUTDIR?
set root [file dirname [file dirname [file normalize [info script]]]]
set out [expr {[llength $argv] ? [lindex $argv 0] : [file join $root docs site shots]}]
file mkdir $out

ztk::keyboard configure -mode on -languages {en-US de}
label .title -text "Sign in" -font {TkDefaultFont 16 bold}
entry .name
entry .mail
pack .title -side top -pady 12
pack .name .mail -side top -fill x -padx 16 -pady 6
.name insert 0 "Ada"
ztk::keyboard field .mail -inputtype email

proc keyOf {pred} {
    foreach k [ztk::keyboard keys] {
        lassign $k kind text
        if {[expr $pred]} { return $k }
    }
    error "no key for $pred"
}
proc center {k} { lassign $k kind text x y w h; list [expr {$x + $w/2}] [expr {$y + $h/2}] }
proc down {k} { ztk::inject . touch down 1 {*}[center $k]; update }
proc up {k} { ztk::inject . touch up 1 {*}[center $k]; update }
proc tap {k} { down $k; up $k }

# The rows of the picture of `.` from Y to the bottom, as a PNG file.
proc shot {name {y0 -1}} {
    global out
    image create photo ::kbimg -data [ztk::snapshot .]
    set w [image width ::kbimg]
    set h [image height ::kbimg]
    if {$y0 >= 0} {
        image create photo ::crop
        ::crop copy ::kbimg -from 0 $y0 $w $h
        ::crop write [file join $out keyboard-$name.png] -format png
        image delete ::crop
    } else {
        ::kbimg write [file join $out keyboard-$name.png] -format png
    }
    image delete ::kbimg
    puts keyboard-$name.png
}
# The top of the layer, less the room of a popup.
proc layerTop {} {
    expr {[winfo height .] - [dict get [ztk::keyboard state] height] - 70}
}

# The popup and the flash of the last release end after 150 ms.
proc settle {} {
    ztk::clock set [expr {[ztk::clock get] + 200}]
    update
}

proc setup {size scheme} {
    settle
    ztk::style scheme $scheme
    wm geometry . $size
    ztk::keyboard level base
    ztk::keyboard page letters
    focus -force .name
    update
}

# The four forms, in the two schemes, and the split tablet.
foreach {form size} {phone 390x844 phone-landscape 844x390 tablet 820x1180 tablet-landscape 1180x820} {
    foreach scheme {light dark} {
        setup $size $scheme
        shot $form-$scheme
    }
}
setup 820x1180 light
ztk::keyboard configure -split 1
shot tablet-split-light
ztk::keyboard configure -split 0

# The pages 123 and #+=, and the bottom row of an email field, on a phone.
setup 390x844 light
ztk::keyboard page 123
shot phone-123-light [layerTop]
ztk::keyboard page #+=
shot phone-symbols-light [layerTop]
focus -force .mail
update
shot phone-email-light [layerTop]
ztk::keyboard field .mail -inputtype position
focus -force .name
update
focus -force .mail
update
shot phone-position-light [layerTop]
ztk::keyboard field .mail -inputtype email
focus -force .name
update

# The popup of a pressed letter on a phone and on a tablet.
foreach {form size} {phone 390x844 tablet 820x1180} {
    setup $size light
    set k [keyOf {$text eq "g"}]
    down $k
    shot popup-$form-light [layerTop]
    up $k
}

# A long press on e: the variants, with é under the finger.
setup 390x844 light
set k [keyOf {$text eq "e"}]
down $k
ztk::clock set [expr {[ztk::clock get] + 600}]
lassign [center $k] cx cy
ztk::inject . touch move 1 $cx [expr {$cy - 1}]
update
lassign [lindex [ztk::keyboard variants] 0] v vx vy vw vh
ztk::inject . touch move 1 [expr {$vx + $vw/2}] [expr {$vy + $vh/2}]
update
shot variants-light [layerTop]
ztk::inject . touch cancel 1 [expr {$vx + $vw/2}] [expr {$vy + $vh/2}]
update

# Shift off, on for one letter, and caps lock.
setup 390x844 light
shot shift-off-light [layerTop]
tap [keyOf {$kind eq "shift"}]
settle
shot shift-once-light [layerTop]
tap [keyOf {$kind eq "shift"}]
settle
shot shift-caps-light [layerTop]

# A pressed special key in each scheme.
foreach scheme {light dark} {
    foreach kind {backspace return globe} {
        setup 390x844 $scheme
        set k [keyOf {$kind eq "$::kind"}]
        down $k
        shot press-$kind-$scheme [layerTop]
        ztk::inject . touch cancel 1 {*}[center $k]
        update
    }
}

# One word typed key by key: a frame with each key down, and one after
# its release, joined into an APNG of 400 ms a frame.
setup 390x844 light
.name delete 0 end
set frames {}
set i 0
foreach ch [split "hello" ""] {
    set k [keyOf {$text eq $::ch}]
    down $k
    shot type-[incr i] [layerTop]
    lappend frames [file join $out keyboard-type-$i.png]
    up $k
    shot type-[incr i] [layerTop]
    lappend frames [file join $out keyboard-type-$i.png]
}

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
set n 0
foreach file $frames {
    set idat {}
    foreach {type data} [chunks $file] {
        switch $type {
            IHDR {
                binary scan $data II w h
                if {$n == 0} {
                    append apng [chunk IHDR $data]
                    append apng [chunk acTL [binary format II [llength $frames] 0]]
                }
            }
            IDAT { append idat $data }
        }
    }
    # 400 ms a frame, and 1200 ms on the last.
    set delay [expr {$n == [llength $frames] - 1 ? 1200 : 400}]
    append apng [chunk fcTL [binary format IIIIIttcc $seq $w $h 0 0 $delay 1000 0 0]]
    incr seq
    if {$n == 0} {
        append apng [chunk IDAT $idat]
    } else {
        append apng [chunk fdAT [binary format I $seq]$idat]
        incr seq
    }
    incr n
    file delete $file
}
append apng [chunk IEND ""]
set f [open [file join $out keyboard-typing-light.png] wb]
puts -nonewline $f $apng
close $f
puts keyboard-typing-light.png
exit
