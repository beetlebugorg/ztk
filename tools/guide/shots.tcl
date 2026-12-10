# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Takes a picture of each widget of spec.tcl in each state, light and
# dark, and writes three files for build.tcl and check.tcl:
#   geom.tcl     the place, the computed style, and the ink box of each picture
#   measure.tcl  the edges and insets of the single-line controls
#   widgets.tcl  the widget commands of this ztk
# Run with ZTK_POPUPS=0, so that a posted menu draws in the window:
#   ztk --headless --scale 3 shots.tcl OUTDIR
set dir [file dirname [info script]]
source [file join $dir spec.tcl]
set out [lindex $argv 0]

namespace eval shots {
    # The pixels of a picture for each logical px (--scale 3).
    variable scale 3
}

proc shots::readFile {path} {
    set f [open $path]
    set data [read $f]
    close $f
    return $data
}

# The styles: a picture shows a state, not a move, so no transitions and
# no fades. The sheet rule goes first: a rule of the theme with the same
# weight wins.
proc shots::setup {} {
    ztk::animate reduce 1
    ztk::style add {
        Frame.sheet { background-color: var(--surface); }
        Frame.sheet Checkbutton, Frame.sheet Radiobutton, Frame.sheet Label, Frame.sheet TFrame, Frame.sheet Frame { background-color: transparent; }
    }
    ztk::style add [readFile [file join $::dir .. .. src themes ember.css]]
}

# The box of the ink inside a widget, in logical px: each pixel that is far
# from the color at the top middle, 2 px inside the widget. That is the
# text, the icons, and the indicators: the parts a callout points beside.
# The scan stays 3 px inside each edge, and clear of the round ends of a
# pill (radius R): the curve of the border is no ink.
proc shots::inkBox {file x y w h r} {
    variable scale
    set img [image create photo -file $file]
    set ref [$img get [expr {int(($x + $w / 2.0) * $scale)}] [expr {($y + 2) * $scale}]]
    set ix [expr {max(3, int(ceil(min($r, $h / 2.0))))}]
    set x0 1e9; set x1 -1; set y0 1e9; set y1 -1
    for {set py [expr {($y + 3) * $scale}]} {$py < ($y + $h - 3) * $scale} {incr py} {
        for {set px [expr {($x + $ix) * $scale}]} {$px < ($x + $w - $ix) * $scale} {incr px} {
            if {[distance [$img get $px $py] $ref] <= 150} continue
            if {$px < $x0} { set x0 $px }
            if {$px > $x1} { set x1 $px }
            if {$py < $y0} { set y0 $py }
            if {$py > $y1} { set y1 $py }
        }
    }
    image delete $img
    if {$x1 < 0} { return {} }
    set s [expr {double($scale)}]
    return [list [expr {$x0 / $s}] [expr {$y0 / $s}] [expr {($x1 + 1) / $s}] [expr {($y1 + 1) / $s}]]
}

# The distance of two colors: the sum of the differences of R, G, and B.
proc shots::distance {c ref} {
    set d 0
    foreach a [lrange $c 0 2] b [lrange $ref 0 2] { incr d [expr {abs($a - $b)}] }
    return $d
}

# Builds the sample of one widget in a fresh sheet and gives its path.
proc shots::sample {spec} {
    foreach c [winfo children .] { destroy $c }
    set ::cv 0; set ::rv x; set ::sv 0; set ::gv s
    set f [frame .sheet -padx 22 -pady 18]
    # The page of the window shows the color of the window, not a panel.
    if {![dict exists $spec sheet]} { ztk::class $f add sheet }
    pack $f -fill both -expand 1
    set w $f.w
    eval [dict get $spec make]
    if {[winfo manager $w] eq ""} { pack $w }
    update
    # A menu: its place in the sheet gets the size of the drawn menu, and
    # the menu is posted over it.
    if {[dict exists $spec post]} {
        set m [subst [dict get $spec post]]
        update
        $w configure -width [winfo reqwidth $m] -height [winfo reqheight $m]
        update
        $m post [winfo rootx $w] [winfo rooty $w]
        update
    }
    return $w
}

proc shots::snapshot {file} {
    set fh [open $file wb]
    puts -nonewline $fh [binary decode base64 [ztk::snapshot .]]
    close $fh
}

# One picture of one state: the file, and its line of geom.tcl.
proc shots::picture {id scheme state script} {
    set spec $::spec::w($id)
    set w [sample $spec]
    eval $script
    update; after 250; update
    set name $id-$scheme-$state
    set file $::out/shots/$name.png
    snapshot $file
    set x [expr {[winfo rootx $w] - [winfo rootx .]}]
    set y [expr {[winfo rooty $w] - [winfo rooty .]}]
    # The ink box of the first state in light: the anatomy points at it.
    set style [ztk::debug style $w]
    set ink {}
    if {$scheme eq "light" && $state eq [lindex [dict keys [dict get $spec states]] 0]} {
        set ink [inkBox $file $x $y [winfo width $w] [winfo height $w] [lindex [dict get $style radius] 0]]
    }
    # The widget that the box rules of the spec style: the widget, or its target.
    set tstyle $style
    if {[dict exists $spec target]} { set tstyle [ztk::debug style [subst [dict get $spec target]]] }
    set line [list $name [list style $style tstyle $tstyle ink $ink x $x y $y \
        w [winfo width $w] h [winfo height $w] W [winfo width .] H [winfo height .]]]
    wm geometry . {}
    return $line
}

proc shots::pictures {} {
    file mkdir $::out/shots
    set geo [open $::out/geom.tcl w]
    foreach scheme {light dark} {
        ztk::style scheme $scheme
        foreach id $::spec::widgets {
            foreach {state script} [dict get $::spec::w($id) states] {
                puts $geo [picture $id $scheme $state $script]
            }
        }
    }
    close $geo
}

# The drawn edges of a control from the style that ztk computed: its left
# and right edge inside the margin, its height, and the inset of its text.
proc shots::drawn {w} {
    set s [ztk::debug style $w]
    lassign [dict get $s margin] mt mr mb ml
    lassign [dict get $s border] bt br bb bl
    lassign [dict get $s padding] pt pr pb pl
    return [list \
        left [expr {[winfo x $w] + $ml}] \
        right [expr {[winfo x $w] + [winfo width $w] - $mr}] \
        height [expr {[winfo height $w] - $mt - $mb}] \
        inset [expr {$ml + $bl + $pl}]]
}

# The alignment of the single-line controls: each in a column with -fill x.
# check.tcl reads measure.tcl for the rule "align".
proc shots::measure {} {
    set mf [open $::out/measure.tcl w]
    foreach scheme {light dark} {
        ztk::style scheme $scheme
        foreach c [winfo children .] { destroy $c }
        foreach {cmd args} {
            ttk::entry {}
            ttk::combobox {-values {a b}}
            ttk::spinbox {-from 0 -to 9}
            ttk::button {-text B}
            ttk::menubutton {-text M}
        } {
            set w .[string map {ttk:: ""} $cmd]
            $cmd $w {*}$args
            pack $w -fill x -padx 10 -pady 4
        }
        update
        foreach w [winfo children .] {
            puts $mf [list $scheme [winfo class $w] [string range $w 1 end] [drawn $w]]
        }
    }
    close $mf
}

# The widget commands of this ztk, for the rule "covers" of check.tcl:
# each command of Tk, ttk, and ztk that makes a window.
# Only the commands that plain ztcl has not: ztcl lists its own in
# tcl-commands.txt, so no command of Tcl runs with a bad argument here.
# bgerror is no widget: it prints the error that it gets.
proc shots::widgets {} {
    set tclcmds [split [readFile $::out/tcl-commands.txt] \n]
    lappend tclcmds bgerror
    set cf [open $::out/widgets.tcl w]
    foreach c [lsort [concat [info commands ::ttk::*] [info commands ::ztk::*] [info commands ::*]]] {
        set n [string trimleft $c :]
        if {![regexp {^((ttk|ztk)::)?[a-z]+$} $n] || $n in $tclcmds || [winfo exists .probe_x]} continue
        if {[catch {$c .probe_x}]} { catch {destroy .probe_x}; continue }
        if {[winfo exists .probe_x]} { puts $cf $n; destroy .probe_x }
    }
    close $cf
}

shots::setup
shots::pictures
shots::measure
shots::widgets
exit
