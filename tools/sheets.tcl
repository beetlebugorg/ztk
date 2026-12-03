# Draws the contact sheets of the docs (ztk#828): one page for each set
# of values, with one cell for each value side by side, so that a reader
# chooses by eye and a fault shows at one look. The values come from the
# code: the reliefs from the message of a bad -relief, and the cursors
# from the map of src/platform/platform.zig, which tools/build-docs.py
# reads and gives in the file CURSORS. Each cell is one picture, drawn
# with ztk::snapshot in OUT/SHEET/CELL-SCHEME.png. OUT/cells.txt has one
# line for each cell, with these fields apart by tabs:
#
#   sheet  the name of the sheet: cursors or reliefs
#   cell   the name of the picture
#   group  the cells of one group must differ, pixel for pixel
#   note   a line under the names, or empty
#   names  the values of the cell, as a reader writes them, apart by "|"
#
#   ztk --headless --scale 2 ?--dark? --allow file,channels tools/sheets.tcl CURSORS OUT SCHEME
#
# tools/build-docs.py runs it two times, for light and for dark.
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

# ---- Cursors ----
# A picture of each shape: ztk draws no cursor of its own, so the
# picture is a drawing of the shape. On the site a reader sees the real
# cursor of the browser over the cell.
proc arrow {c x y} {
    $c create polygon [list $x $y $x [expr {$y+20}] [expr {$x+5}] [expr {$y+15}] [expr {$x+9}] [expr {$y+23}] \
        [expr {$x+12}] [expr {$y+22}] [expr {$x+8}] [expr {$y+14}] [expr {$x+14}] [expr {$y+14}]] -fill black -outline white -width 1.5
}
proc dbl {c x0 y0 x1 y1} {
    $c create line $x0 $y0 $x1 $y1 -arrow both -arrowshape {7 8 4} -width 3 -fill white
    $c create line $x0 $y0 $x1 $y1 -arrow both -arrowshape {6 7 3} -width 1.5 -fill black
}
proc glyph {c shape} {
    switch -- $shape {
        default { arrow $c 12 6 }
        pointer {
            # A hand with the index finger up.
            $c create rectangle 15 5 20 20 -fill white -outline black -width 1.5
            $c create polygon 11 18 28 15 29 26 24 31 14 31 9 22 -fill white -outline black -width 1.5
            $c create line 20 18 20 24 -fill black
            $c create line 24 17 24 24 -fill black
        }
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
        move { dbl $c 18 4 18 32; dbl $c 4 18 32 18 }
        not_allowed {
            $c create oval 7 7 29 29 -outline #dc2626 -width 3 -fill white
            $c create line 11 25 25 11 -width 3 -fill #dc2626
        }
        help {
            arrow $c 5 4
            $c create oval 18 16 32 30 -fill #2563eb -outline white -width 1.5
            $c create text 25 23 -text ? -fill white -font {Helvetica 9 bold}
        }
        grab {
            # An open hand: four fingers apart.
            foreach x {10 15 20 25} { $c create rectangle $x 6 [expr {$x+4}] 18 -fill white -outline black -width 1.2 }
            $c create rectangle 9 16 30 29 -fill white -outline black -width 1.5
        }
        grabbing {
            # A closed hand: the fingers bent over the palm.
            $c create rectangle 9 12 29 28 -fill white -outline black -width 1.5
            foreach x {13 17 21 25} { $c create line $x 12 $x 17 -fill black }
        }
        ew_resize { dbl $c 5 18 31 18 }
        ns_resize { dbl $c 18 5 18 31 }
        nwse_resize { dbl $c 8 8 28 28 }
        nesw_resize { dbl $c 28 8 8 28 }
        default_unknown {}
    }
}
# The shapes in the order of the enum, each with the Tk names that give it.
set shapes {}
foreach {name shape} $map {
    if {$name eq "*"} { lappend shapes $shape; continue }
    dict lappend tk $shape $name
}
set drawn {default pointer text wait progress crosshair move not_allowed help grab grabbing ew_resize ns_resize nwse_resize nesw_resize}
foreach shape $shapes {
    if {$shape ni $drawn} { error "the cursor shape $shape has no drawing in tools/sheets.tcl" }
    destroy .f
    ttk::frame .f -padding 8
    pack .f
    # The canvas has the background of a frame of the theme.
    frame .probe
    set bg [.probe cget -background]
    destroy .probe
    canvas .f.w -width 36 -height 36 -highlightthickness 0 -borderwidth 0 -background $bg
    pack .f.w
    glyph .f.w $shape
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
