# Draws the contact sheets of the docs (ztk#828): one page for each set
# of values, with one cell for each value side by side, so that a reader
# chooses by eye and a fault shows at one look. The values come from the
# code: the reliefs from the message of a bad -relief, and the cursors
# from the map of src/platform/platform.zig, which tools/site-prepare.tcl
# reads and gives in the file CURSORS. Each cell is one picture, drawn
# with ztk::snapshot in OUT/SHEET/CELL-SCHEME.png. OUT/cells.txt has one
# line for each cell, with these fields apart by tabs:
#
#   sheet  the name of the sheet: canvas, cursors, or reliefs
#   cell   the name of the picture
#   group  the cells of one group must differ, pixel for pixel
#   note   a line under the names, or empty
#   names  the values of the cell, as a reader writes them, apart by "|"
#
#   ztk --headless --scale 2 ?--dark? --allow file,channels tools/sheets.tcl CURSORS OUT SCHEME
#
# tools/site-prepare.tcl runs it two times, for light and for dark.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

lassign $argv cursors out scheme
set fh [open $cursors r]
set map [string trim [read $fh]]
close $fh
file mkdir $out
set cells {}

proc shot {sheet cell} {
    set path [file join $::out $sheet "$cell-$::scheme.png"]
    file mkdir [file dirname $path]
    update
    set fh [open $path wb]
    puts -nonewline $fh [binary decode base64 [ztk::snapshot .f]]
    close $fh
}

# ---- Reliefs ----
# The values are the list of the message of a bad -relief, so a new
# relief of the code gets its cell.
catch {frame .probe -relief ?} msg
destroy .probe
if {![regexp {must be (.*)$} $msg -> list]} { error "no list of reliefs in: $msg" }
set reliefs [lmap r [split [string map {", or " ", " " or " ", "} $list] ,] { string trim $r }]
foreach bw {1 2 4} {
    foreach r $reliefs {
        destroy .f
        ttk::frame .f -padding 8
        pack .f
        # A gray fill, light or dark, so the flat relief shows its box and
        # the shades of the others show on it.
        frame .f.w -width 60 -height 30 -relief $r -borderwidth $bw -background [expr {$::scheme eq "dark" ? "#4a4a4a" : "#d9d9d9"}]
        pack .f.w
        shot reliefs $r-$bw
        lappend cells [dict create sheet reliefs cell $r-$bw names [list "-relief $r"] note "-borderwidth $bw" group "width $bw"]
    }
}

# ---- The canvas ----
# The styles of the lines of the canvas: the cap styles, the join
# styles, the arrows, and the arc styles come from the message of a bad
# value, so a new value of the code gets its cell. The dash patterns are
# the forms of the manual page of Tk.
proc choices {script} {
    catch {uplevel #0 $script} msg
    if {![regexp {must be (.*)$} $msg -> list]} { error "no list of values in: $msg" }
    lmap v [split [string map {", or " ", " " or " ", "} $list] ,] { string trim $v }
}
proc cvs {} {
    destroy .f
    ttk::frame .f -padding 8
    pack .f
    canvas .f.c -width 90 -height 40 -highlightthickness 0 -borderwidth 0 -background [expr {$::scheme eq "dark" ? "#2b2b2b" : "white"}]
    pack .f.c
    return .f.c
}
set ink [expr {$scheme eq "dark" ? "#e6e6e6" : "black"}]
canvas .probe
foreach v [choices {.probe create line 0 0 1 1 -capstyle ?}] {
    set c [cvs]
    $c create line 20 20 70 20 -width 12 -capstyle $v -fill $ink
    $c create line 20 20 70 20 -width 1 -fill red
    shot canvas cap-$v
    lappend cells [dict create sheet canvas cell cap-$v names [list "-capstyle $v"] note "-width 12" group cap]
}
foreach v [choices {.probe create line 0 0 1 1 -joinstyle ?}] {
    set c [cvs]
    $c create line 15 34 45 8 75 34 -width 10 -joinstyle $v -fill $ink
    shot canvas join-$v
    lappend cells [dict create sheet canvas cell join-$v names [list "-joinstyle $v"] note "-width 10" group join]
}
foreach v [choices {.probe create line 0 0 1 1 -arrow ?}] {
    set c [cvs]
    $c create line 15 20 75 20 -width 2 -arrow $v -fill $ink
    shot canvas arrow-$v
    lappend cells [dict create sheet canvas cell arrow-$v names [list "-arrow $v"] note "" group arrow]
}
foreach v [choices {.probe create arc 0 0 1 1 -style ?}] {
    set c [cvs]
    $c create arc 30 5 60 35 -start 30 -extent 240 -style $v -outline $ink -fill [expr {$v eq "arc" ? "" : "#4a90d9"}] -width 2
    shot canvas style-$v
    lappend cells [dict create sheet canvas cell style-$v names [list "-style $v"] note "-start 30 -extent 240" group style]
}
set n 0
foreach v {. - -. -.. , _ {6 4} {2 4 8 4}} {
    set c [cvs]
    $c create line 8 20 82 20 -width 2 -dash $v -fill $ink
    shot canvas dash-[incr n]
    lappend cells [dict create sheet canvas cell dash-$n names [list "-dash {$v}"] note "-width 2" group dash]
}
foreach v {false true raw} {
    set c [cvs]
    $c create line 10 34 30 6 60 34 80 6 -width 2 -smooth $v -fill $ink
    shot canvas smooth-$v
    lappend cells [dict create sheet canvas cell smooth-$v names [list "-smooth $v"] note "" group smooth]
}
destroy .probe

# ---- Cursors ----
# A picture of each shape: ztk draws no cursor of its own, so the
# picture is a drawing of the shape. On the site a reader sees the real
# cursor of the browser over the cell.
proc arrow {c x y} {
    $c create polygon [list $x $y $x [expr {$y+20}] [expr {$x+5}] [expr {$y+15}] [expr {$x+9}] [expr {$y+23}] \
        [expr {$x+12}] [expr {$y+22}] [expr {$x+8}] [expr {$y+14}] [expr {$x+14}] [expr {$y+14}]] -fill black -outline white -width 1.5
}
# The hands are the art of the cursors of ztk, in src/platform/cursors/:
# the files that make the cursors of Windows. The canvas draws each path
# of a file as a vector, so the cell is sharp at each scale. A file has
# paths of two forms: "M X Y L X Y", a line with the width and the color
# of its group and round ends, and "M X Y Q X Y X Y ... Z", a smooth
# outline. Each Q curve ends at the middle of two control points, so the
# control points are the points of a smooth polygon of the canvas, and
# the two curves are the same.
#
# The canvas draws a stroke of odd width half a unit lower and to the
# right, as Tk on X11 puts it on the centers of the pixels, and a fill
# with no such shift. So each stroke here of odd width moves back by half
# a unit, and the fill of a palm is an item of its own: the three layers
# then sit on the same lines as in the file.
proc unshift {c id w} {
    if {round(max($w, 1)) % 2 == 1} { $c move $id -0.5 -0.5 }
}
proc hand {c shape} {
    set fh [open [file join [file dirname [info script]] .. src platform cursors $shape.svg] r]
    set svg [read $fh]
    close $fh
    foreach {- attrs body} [regexp -all -inline {<g ([^>]*)>((?:\s*<path[^>]*/>)*)\s*</g>} $svg] {
        regexp {stroke="([^"]+)"} $attrs -> col
        set gw 1
        regexp {stroke-width="([^"]+)"} $attrs -> gw
        foreach {- d pattrs} [regexp -all -inline {<path d="([^"]+)"([^>]*)/>} $body] {
            set w $gw
            regexp {stroke-width="([^"]+)"} $pattrs -> w
            if {[regexp {^M([-\d.]+) ([-\d.]+) L([-\d.]+) ([-\d.]+)$} $d -> x0 y0 x1 y1]} {
                unshift $c [$c create line $x0 $y0 $x1 $y1 -width $w -fill $col -capstyle round] $w
            } else {
                # Each Q goes from the middle of the side before its
                # control point to the middle of the side after it; the
                # canvas gets 8 points of each curve, so the fill and the
                # edge follow the same line as the file.
                set ctl {}
                foreach {- x y} [regexp -all -inline {Q([-\d.]+) ([-\d.]+)} $d] { lappend ctl [list $x $y] }
                set n [llength $ctl]
                set pts {}
                for {set i 0} {$i < $n} {incr i} {
                    lassign [lindex $ctl [expr {($i + $n - 1) % $n}]] ax ay
                    lassign [lindex $ctl $i] px py
                    lassign [lindex $ctl [expr {($i + 1) % $n}]] bx by
                    set x0 [expr {($ax + $px) / 2.0}]; set y0 [expr {($ay + $py) / 2.0}]
                    set x1 [expr {($px + $bx) / 2.0}]; set y1 [expr {($py + $by) / 2.0}]
                    for {set k 0} {$k < 8} {incr k} {
                        set u [expr {$k / 8.0}]
                        lappend pts [expr {(1-$u)*(1-$u)*$x0 + 2*(1-$u)*$u*$px + $u*$u*$x1}] [expr {(1-$u)*(1-$u)*$y0 + 2*(1-$u)*$u*$py + $u*$u*$y1}]
                    }
                }
                $c create polygon $pts -fill $col -outline ""
                unshift $c [$c create polygon $pts -fill "" -outline $col -width $w -joinstyle round] $w
            }
        }
    }
}
# Arrows with a head at both ends, one for each 4 numbers of ARGS. The
# light edges of all come first, so a dark line of one arrow is never
# under the edge of another.
proc dbl {c args} {
    foreach {x0 y0 x1 y1} $args { $c create line $x0 $y0 $x1 $y1 -arrow both -arrowshape {7 8 4} -width 3 -fill white }
    foreach {x0 y0 x1 y1} $args { $c create line $x0 $y0 $x1 $y1 -arrow both -arrowshape {6 7 3} -width 1.5 -fill black }
}
proc glyph {c shape} {
    switch -- $shape {
        default { arrow $c 12 6 }
        pointer { hand $c pointer }
        text {
            foreach {w col} {4 white 2 black} {
                $c create line 18 7 18 29 -width $w -fill $col
                $c create line 14 7 22 7 -width $w -fill $col
                $c create line 14 29 22 29 -width $w -fill $col
            }
        }
        wait {
            $c create oval 7 7 29 29 -fill white -outline black -width 2
            $c create line 18 18 18 10 -width 2 -fill black
            $c create line 18 18 24 21 -width 2 -fill black
        }
        progress {
            arrow $c 6 4
            $c create oval 19 19 31 31 -fill white -outline black -width 1.5
            $c create arc 19 19 31 31 -start 90 -extent 270 -style arc -outline #2563eb -width 2.5
        }
        crosshair {
            foreach {w col} {3.5 white 1.5 black} {
                $c create line 18 5 18 31 -width $w -fill $col
                $c create line 5 18 31 18 -width $w -fill $col
                $c create oval 14 14 22 22 -outline $col -width $w
            }
        }
        move { dbl $c 18 4 18 32 4 18 32 18 }
        not_allowed {
            $c create oval 7 7 29 29 -outline #dc2626 -width 3 -fill white
            $c create line 11 25 25 11 -width 3 -fill #dc2626
        }
        help {
            arrow $c 5 4
            $c create oval 18 16 32 30 -fill #2563eb -outline white -width 1.5
            $c create text 25 23 -text ? -fill white -font {Helvetica 9 bold}
        }
        grab { hand $c grab }
        grabbing { hand $c grabbing }
        ew_resize { dbl $c 5 18 31 18 }
        ns_resize { dbl $c 18 5 18 31 }
        nwse_resize { dbl $c 8 8 28 28 }
        nesw_resize { dbl $c 28 8 8 28 }
        default_unknown {}
        none {
            # No pointer: a dashed box marks the empty place.
            $c create rectangle 6 6 30 30 -outline #9ca3af -width 1.5 -dash {3 3}
        }
    }
}
# The shapes in the order of the enum, each with the Tk names that give it.
set shapes {}
foreach {name shape} $map {
    if {$name eq "*"} { lappend shapes $shape; continue }
    dict lappend tk $shape $name
}
set drawn {default pointer text wait progress crosshair move not_allowed help grab grabbing ew_resize ns_resize nwse_resize nesw_resize none}
foreach shape $shapes {
    if {$shape ni $drawn} { error "the cursor shape $shape has no drawing in tools/sheets.tcl" }
    destroy .f
    ttk::frame .f -padding 8
    pack .f
    # The canvas has the background of a frame of the theme.
    frame .probe
    set bg [.probe cget -background]
    destroy .probe
    # The drawings are 36 units, and a hand with its light edge needs 2
    # more on each side, as the box of its file has.
    canvas .f.w -width 40 -height 40 -highlightthickness 0 -borderwidth 0 -background $bg
    pack .f.w
    glyph .f.w $shape
    .f.w move all 2 2
    shot cursors $shape
    set names {}
    if {[dict exists $tk $shape]} { set names [lmap n [dict get $tk $shape] { string cat "-cursor " $n }] }
    lappend cells [dict create sheet cursors cell $shape names $names note "CSS [string map {_ -} $shape]" group all]
}

set fh [open [file join $out cells.txt] w]
fconfigure $fh -encoding utf-8
foreach c $cells {
    puts $fh [join [list [dict get $c sheet] [dict get $c cell] [dict get $c group] [dict get $c note] [join [dict get $c names] |]] \t]
}
close $fh
exit
