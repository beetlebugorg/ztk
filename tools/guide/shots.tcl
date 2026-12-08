# SPDX-License-Identifier: BSD-2-Clause
# Takes a picture of each widget of spec.tcl in each state, light and
# dark, and writes the place of the widget in each picture to geom.tcl.
# Run: ztk --headless --scale 3 shots.tcl OUTDIR
set dir [file dirname [info script]]
source [file join $dir spec.tcl]
set out [lindex $argv 0]
file mkdir $out/shots
# The sheet rule goes first: a rule of the theme with the same weight wins.
# A picture shows a state, not a move: no transitions, no fades.
ztk::animate reduce 1
ztk::style add {Frame.sheet { background-color: var(--surface); } Frame.sheet Checkbutton, Frame.sheet Radiobutton, Frame.sheet Label, Frame.sheet TFrame, Frame.sheet Frame { background-color: transparent; }}
set f [open [file join $dir ember.css]]; ztk::style add [read $f]; close $f
# The box of the ink inside a widget, in logical px: each pixel that is far
# from the color at the top middle, 2 px inside the widget. That is the
# text, the icons, and the indicators: the parts a callout points beside.
proc inkBox {file x y w h} {
    set S 3
    set img [image create photo -file $file]
    set ref [$img get [expr {int(($x + $w / 2.0) * $S)}] [expr {($y + 2) * $S}]]
    set x0 1e9; set x1 -1; set y0 1e9; set y1 -1
    for {set py [expr {($y + 3) * $S}]} {$py < ($y + $h - 3) * $S} {incr py} {
        for {set px [expr {($x + 3) * $S}]} {$px < ($x + $w - 3) * $S} {incr px} {
            set c [$img get $px $py]
            set d [expr {abs([lindex $c 0]-[lindex $ref 0]) + abs([lindex $c 1]-[lindex $ref 1]) + abs([lindex $c 2]-[lindex $ref 2])}]
            if {$d > 150} {
                if {$px < $x0} { set x0 $px }; if {$px > $x1} { set x1 $px }
                if {$py < $y0} { set y0 $py }; if {$py > $y1} { set y1 $py }
            }
        }
    }
    image delete $img
    if {$x1 < 0} { return {} }
    return [list [expr {$x0 / double($S)}] [expr {$y0 / double($S)}] [expr {($x1 + 1) / double($S)}] [expr {($y1 + 1) / double($S)}]]
}
set geo [open $out/geom.tcl w]
foreach scheme {light dark} {
    ztk::style scheme $scheme
    foreach id $::spec::widgets {
        set spec $::spec::w($id)
        foreach {state script} [dict get $spec states] {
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
            # A menu: its place in the sheet gets the size of the menu, and
            # the menu is posted over it. Run with ZTK_POPUPS=0, so the menu
            # draws in the window and the picture has it.
            if {[dict exists $spec post]} {
                set m [subst [dict get $spec post]]
                update
                # The requested size of a menu is the size of the drawn menu.
                $w configure -width [winfo reqwidth $m] -height [winfo reqheight $m]
                update
                $m post [winfo rootx $w] [winfo rooty $w]
                update
            }
            eval $script
            update; after 250; update
            set name $id-$scheme-$state
            set fh [open $out/shots/$name.png wb]
            puts -nonewline $fh [binary decode base64 [ztk::snapshot .]]
            close $fh
            set gx [expr {[winfo rootx $w]-[winfo rootx .]}]; set gy [expr {[winfo rooty $w]-[winfo rooty .]}]
            set tb {}
            if {$scheme eq "light" && $state eq [lindex [dict keys [dict get $spec states]] 0]} { set tb [inkBox $out/shots/$name.png $gx $gy [winfo width $w] [winfo height $w]] }
            set sty [ztk::debug style $w]
            # The widget that the box rules of the spec style: the widget, or its target.
            set tsty $sty
            if {[dict exists $spec target]} { set tsty [ztk::debug style [subst [dict get $spec target]]] }
            puts $geo [list $name [list style $sty tstyle $tsty ink $tb x [expr {[winfo rootx $w]-[winfo rootx .]}] y [expr {[winfo rooty $w]-[winfo rooty .]}] w [winfo width $w] h [winfo height $w] W [winfo width .] H [winfo height .]]]
            wm geometry . {}
        }
    }
}
close $geo

# The alignment of the single-line controls: each in a column with -fill x,
# measured from the style that ztk computed. check.tcl reads measure.tcl.
proc drawn {w} {
    set s [ztk::debug style $w]
    lassign [dict get $s margin] mt mr mb ml; lassign [dict get $s border] bt br bb bl; lassign [dict get $s padding] pt pr pb pl
    return [list left [expr {[winfo x $w] + $ml}] right [expr {[winfo x $w] + [winfo width $w] - $mr}] height [expr {[winfo height $w] - $mt - $mb}] inset [expr {$ml + $bl + $pl}]]
}
set mf [open $out/measure.tcl w]
foreach scheme {light dark} {
    ztk::style scheme $scheme
    foreach c [winfo children .] { destroy $c }
    foreach {kind c a} {field ttk::entry {} field ttk::combobox {-values {a b}} field ttk::spinbox {-from 0 -to 9} button ttk::button {-text B} button ttk::menubutton {-text M}} {
        set w .[string map {ttk:: ""} $c]; $c $w {*}$a; pack $w -fill x -padx 10 -pady 4
    }
    update
    foreach w [winfo children .] { puts $mf [list $scheme [winfo class $w] [string range $w 1 end] [drawn $w]] }
}
close $mf

# The widget commands of this ztk, for the rule "covers" of check.tcl.
# Only the commands that plain ztcl has not: ztcl lists its own in
# tcl-commands.txt, so no command of Tcl runs with a bad argument here.
set tf [open $out/tcl-commands.txt]; set tclcmds [split [read $tf] \n]; close $tf
set cf [open $out/widgets.tcl w]
foreach c [lsort [concat [info commands ::ttk::*] [info commands ::*]]] {
    set n [string trimleft $c :]
    if {![regexp {^(ttk::)?[a-z]+$} $n] || $n in $tclcmds || [winfo exists .probe_x]} continue
    if {[catch {$c .probe_x}]} { catch {destroy .probe_x}; continue }
    if {[winfo exists .probe_x]} { puts $cf $n; destroy .probe_x }
}
close $cf
exit
