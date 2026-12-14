# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Compares the pages that ztk draws from a PDF with the pages of
# pdftoppm (ztk#1756). It draws each page with `ztk::draw pdfpage` and
# `ztk::draw render` over white, and with `pdftoppm -r DPI`, at each DPI,
# and prints the share of the pixels whose largest difference of a
# channel is more than the threshold. With no file it makes a set of
# PDF files with `ztcl::pdf create`: paths and clips, text at four
# sizes, turned text, an image, shadings, a group with an opacity, and a
# tiling of text.
# Use: ztk --headless --allow file,exec,package,channels tools/pdf-pixels.tcl
#        ?-dpi {72 144}? ?-threshold 32? ?-max PERCENT? ?-keep DIR? ?file.pdf ...?
# With -max, it exits with 1 when a page has a larger share.

package require ztcl::pdf

set dpis {72 144}
set threshold 32
set max ""
set keep ""
set files {}
for {set i 0} {$i < $argc} {incr i} {
    set a [lindex $argv $i]
    switch -- $a {
        -dpi { set dpis [lindex $argv [incr i]] }
        -threshold { set threshold [lindex $argv [incr i]] }
        -max { set max [lindex $argv [incr i]] }
        -keep { set keep [lindex $argv [incr i]] }
        default { lappend files $a }
    }
}
set root [file dirname [file dirname [file normalize [info script]]]]
set tmp [file join [expr {[info exists ::env(TMPDIR)] ? $::env(TMPDIR) : "/tmp"}] ztk-pdf-pixels-[pid]]
file mkdir $tmp

proc slurp {path} {
    set f [open $path rb]
    set b [read $f]
    close $f
    return $b
}

proc save {d name} {
    set path [file join $::tmp $name.pdf]
    set f [open $path wb]
    puts -nonewline $f [ztcl::pdf bytes $d]
    close $f
    return $path
}

# The set of files of ztcl::pdf create, each with one page of 300 by 200.
proc makeSet {} {
    set font [slurp [file join $::root assets/fonts/LiberationSans-Regular.ttf]]
    set out {}

    set d [ztcl::pdf create]
    set p [ztcl::pdf page $d 300 200]
    ztcl::pdf rect $d $p 20 20 120 70 -fill {0.8 0.1 0.1}
    ztcl::pdf path $d $p {M 160 20 h 120 v 70 h -120 z} -stroke {0 0 0.6} -width 4
    ztcl::pdf path $d $p {M 20 120 C 60 190 120 100 150 180 L 280 120 Z} -fill {0.1 0.5 0.2}
    ztcl::pdf line $d $p 20 110 280 110 -width 1 -color {0 0 0}
    ztcl::pdf save $d $p
    ztcl::pdf clip $d $p {M 200 150 a 30 30 0 1 1 60 0 a 30 30 0 1 1 -60 0 z}
    ztcl::pdf rect $d $p 190 120 80 70 -fill {0.9 0.6 0}
    ztcl::pdf restore $d $p
    lappend out [save $d paths]

    set d [ztcl::pdf create]
    set p [ztcl::pdf page $d 300 200]
    set f [ztcl::pdf font $d $font]
    set y 180
    foreach size {6 9 12 24} {
        ztcl::pdf text $d $p $f $size 10 $y "The quick brown fox jumps over 0123456789"
        set y [expr {$y - $size * 2}]
    }
    lappend out [save $d text]

    set d [ztcl::pdf create]
    set p [ztcl::pdf page $d 300 200]
    set f [ztcl::pdf font $d $font]
    ztcl::pdf save $d $p
    ztcl::pdf transform $d $p {0.866 0.5 -0.5 0.866 60 30}
    ztcl::pdf text $d $p $f 14 0 0 "Turned text at 30 degrees"
    ztcl::pdf restore $d $p
    lappend out [save $d turned]

    set d [ztcl::pdf create]
    set p [ztcl::pdf page $d 300 200]
    image create photo src -width 8 -height 4
    for {set x 0} {$x < 8} {incr x} {
        for {set y 0} {$y < 4} {incr y} {
            src put [format #%02x%02x%02x [expr {$x * 32}] [expr {$y * 64}] 160] -to $x $y
        }
    }
    set png [src data -format png]
    if {![string match "\x89PNG*" $png]} { set png [binary decode base64 $png] }
    ztcl::pdf place $d $p [lindex [ztcl::pdf image $d $png] 0] 20 20 260 130
    lappend out [save $d image]

    set d [ztcl::pdf create]
    set p [ztcl::pdf page $d 300 200]
    set ax [ztcl::pdf shading $d -coords {0 0 300 0} -stops {0 {1 0 0} 0.5 {1 1 0} 1 {0 0 1}}]
    ztcl::pdf path $d $p {M 0 110 h 300 v 90 h -300 z} -paint $ax
    set rad [ztcl::pdf shading $d -type radial -coords {150 50 0 150 50 50} -stops {0 {1 1 1} 1 {0 0.3 0}}]
    ztcl::pdf path $d $p {M 0 0 h 300 v 100 h -300 z} -paint $rad
    lappend out [save $d shading]

    set d [ztcl::pdf create]
    set p [ztcl::pdf page $d 300 200]
    ztcl::pdf rect $d $p 20 20 260 160 -fill {0 0 0.7}
    ztcl::pdf group $d $p begin -opacity 0.5
    ztcl::pdf rect $d $p 60 60 180 80 -fill {1 1 0}
    ztcl::pdf group $d $p end
    lappend out [save $d group]

    set d [ztcl::pdf create]
    set p [ztcl::pdf page $d 300 200]
    set f [ztcl::pdf font $d $font]
    for {set y 190} {$y > 0} {incr y -11} {
        ztcl::pdf text $d $p $f 9 4 $y "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do"
    }
    lappend out [save $d page-of-text]
    return $out
}

# The rows of a photo as lists of {r g b}.
proc rows {photo} {
    set w [image width $photo]
    set h [image height $photo]
    set out {}
    foreach row [$photo data] {
        set r {}
        foreach c $row { lappend r [scan $c #%2x%2x%2x] }
        lappend out $r
    }
    return $out
}

# The share of the pixels, in percent, whose largest channel difference
# is more than the threshold, and the mean difference.
proc compare {a b} {
    set n 0
    set far 0
    set sum 0
    foreach ra [rows $a] rb [rows $b] {
        foreach pa $ra pb $rb {
            if {$pa eq "" || $pb eq ""} { incr n; incr far; continue }
            set d 0
            foreach x $pa y $pb {
                set e [expr {abs($x - $y)}]
                if {$e > $d} { set d $e }
            }
            incr n
            incr sum $d
            if {$d > $::threshold} { incr far }
        }
    }
    return [list [expr {100.0 * $far / max($n, 1)}] [expr {double($sum) / max($n, 1)}]]
}

if {$files eq ""} { set files [makeSet] }
set bad 0
ztk::draw create pg
puts [format "%-16s %4s %4s %9s %8s %8s" file page dpi size over% mean]
foreach path $files {
    set d [ztcl::pdf open [slurp $path]]
    set pages [ztcl::pdf pages $d]
    for {set n 1} {$n <= $pages} {incr n} {
        foreach dpi $dpis {
            set size [ztk::draw pdfpage pg $d $n -scale [expr {$dpi / 72.0}]]
            lassign $size w h
            set w [expr {int(ceil($w))}]
            set h [expr {int(ceil($h))}]
            catch {image delete ours theirs}
            image create photo ours -width $w -height $h
            ours put white -to 0 0 $w $h
            image create photo drawn
            ztk::draw render pg drawn $w $h
            ours copy drawn
            image delete drawn
            set base [file join $tmp page]
            exec pdftoppm -r $dpi -f $n -l $n -singlefile $path $base
            image create photo theirs -file $base.ppm
            # pdftoppm rounds the size of the page; compare the part that both have.
            set cw [expr {min($w, [image width theirs])}]
            set ch [expr {min($h, [image height theirs])}]
            foreach ph {ours theirs} {
                image create photo cut -width $cw -height $ch
                cut copy $ph -from 0 0 $cw $ch
                $ph blank
                $ph configure -width $cw -height $ch
                $ph copy cut
                image delete cut
            }
            lassign [compare ours theirs] over mean
            set name [file rootname [file tail $path]]
            puts [format "%-16s %4d %4d %9s %8.3f %8.2f" $name $n $dpi ${cw}x$ch $over $mean]
            if {$keep ne ""} {
                file mkdir $keep
                ours write [file join $keep $name-$n-$dpi-ztk.png] -format png
                theirs write [file join $keep $name-$n-$dpi-pdftoppm.png] -format png
            }
            if {$max ne "" && $over > $max} { set bad 1 }
        }
    }
}
file delete -force $tmp
exit $bad
