# The view: the canvas with the page and its grid, the rulers, the zoom,
# the pan, and the marks of the tools. The layers of the canvas keep the
# parts apart, from the bottom:
#   page    the paper, locked, so a click and a snap never take it
#   grid    the lines of the grid, locked, hidden by View > Grid
#   default the shapes
#   marks   the outline of a shape that the user draws and the guides of
#           a snap, locked; `history quiet` keeps them out of the undo
namespace eval vector::view {
    variable size {640 440}   ;# the page, in canvas units
    variable step 10          ;# the grid of the snap
    variable major 4          ;# a line of the grid each 4 steps
    variable show
    array set show {rulers 1 grid 1 snap 1 smart 1}
}

# The colors of the parts that are not shapes, for the scheme of ztk.
proc vector::view::color {part} {
    set dark [expr {[ztk::style scheme] eq "dark"}]
    return [dict get [expr {$dark
        ? {desk #17191d page #ffffff grid #e6e9ee mark #60a5fa}
        : {desk #e4e7ec page #ffffff grid #edf0f4 mark #2563eb}}] $part]
}

proc vector::view::create {c} {
    variable step
    canvas $c -highlightthickness 0 -borderwidth 0 -takefocus 1 \
        -background [color desk] -grid $step -width 560 -height 380
    $c layer create page -below default -locked 1
    $c layer create grid -above page -locked 1
    $c layer create marks -locked 1
    $c layer current default
    page $c
    ztk::canvas rulers $c
    # The history starts after the page, so an undo never takes it away.
    $c history on -limit 200
    $c changes on
    bind $c <MouseWheel> [list vector::view::wheel $c %D %x %y]
    bind $c <Button-2> [list $c scan mark %x %y]
    bind $c <B2-Motion> [list $c scan dragto %x %y 1]
    bind $c <Configure> [list vector::view::fitOnce $c]
    return $c
}

# The paper and the lines of the grid. They are items of their locked
# layers, made before the history starts.
proc vector::view::page {c} {
    variable size
    variable step
    variable major
    lassign $size w h
    $c delete paper gridline
    $c create rectangle 0 0 $w $h -fill [color page] -outline "" -tags paper
    $c layer set paper page
    set d [expr {$step * $major}]
    for {set x $d} {$x < $w} {incr x $d} {
        $c create line $x 0 $x $h -fill [color grid] -strokescale 0 -tags gridline
    }
    for {set y $d} {$y < $h} {incr y $d} {
        $c create line 0 $y $w $y -fill [color grid] -strokescale 0 -tags gridline
    }
    $c layer set gridline grid
}

# The window shows the whole page the first time it has a size.
proc vector::view::fitOnce {c} {
    bind $c <Configure> {}
    after idle [list vector::view::fit $c]
}

proc vector::view::fit {c} {
    variable size
    lassign $size w h
    set m 24
    $c view box -$m -$m [expr {$w + $m}] [expr {$h + $m}]
}

# Zooms by FACTOR about the window point X Y, or the center.
proc vector::view::zoom {c factor {x ""} {y ""}} {
    if {$x eq ""} {
        set x [expr {[winfo width $c] / 2}]
        set y [expr {[winfo height $c] / 2}]
    }
    $c view zoom $factor $x $y
}

proc vector::view::wheel {c delta x y} {
    zoom $c [expr {pow(1.1, $delta / 120.0)}] $x $y
    return -code break
}

# The settings of the View menu.
proc vector::view::apply {c} {
    variable show
    variable step
    if {$show(rulers)} { ztk::canvas rulers $c } else { ztk::canvas rulers $c off }
    $c layer configure grid -visible $show(grid)
    $c configure -grid [expr {$show(snap) ? $step : ""}]
}

# The best snap of the canvas point X Y, as `canvas snap` gives it, with
# the grid and the smart guides of the View menu. FROM is the point
# before it on a line: the angle of the segment then snaps to 0, 45, or
# 90 degrees too. The guides of the snap show in the marks layer.
proc vector::view::snap {c x y {from {}}} {
    variable show
    set kinds [expr {$show(smart) ? {edge center} : {}}]
    set opts [list -exclude drawing]
    if {$from ne ""} {
        lappend opts -from $from
        if {$show(smart)} { lappend kinds angle }
    }
    set r [$c snap $x $y {*}$opts -smart $kinds]
    guides $c [expr {$r eq "" ? {} : [dict get $r guides]}]
    if {$r eq ""} { return [list $x $y] }
    return [list [dict get $r x] [dict get $r y]]
}

# Draws the guide lines LINES (each x0 y0 x1 y1), or takes them away.
proc vector::view::guides {c lines} {
    $c history quiet {
        $c delete guide
        foreach l $lines {
            $c create line {*}$l -fill [color mark] -dash {3 2} -strokescale 0 -tags guide
        }
        if {[llength $lines]} { $c layer set guide marks }
    }
}

# The outline of a shape that the user draws: an item with the tag
# `drawing` in the marks layer, kept out of the history.
proc vector::view::sketch {c type xy args} {
    $c history quiet {
        $c delete drawing
        if {[llength $xy] >= 4} {
            $c create $type {*}$xy {*}$args -tags drawing
            $c layer set drawing marks
        }
    }
}

proc vector::view::clearMarks {c} {
    $c history quiet { $c delete drawing guide }
}
