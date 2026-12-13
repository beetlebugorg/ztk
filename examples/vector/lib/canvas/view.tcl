# The view: the canvas with the page and its grid, the rulers, the zoom,
# the pan, and the marks of the tools. The layers of the canvas keep the
# parts apart, from the bottom:
#   page    the paper, locked, so a click and a snap never take it
#   grid    the lines of the grid, locked, hidden by View > Grid
#   default the shapes
#   marks   the outline of a shape that the user draws and the guides of
#           a snap, locked; `history quiet` keeps them out of the undo
namespace eval vector::view {
    variable size {640 400}   ;# the page, in canvas units
    variable follow 1         ;# the view fits the page at each resize
    variable step 10          ;# the grid of the snap
    variable major 4          ;# a line of the grid each 4 steps
    variable show
    array set show {rulers 1 grid 1 snap 1 smart 1}
}

# The colors of the parts that are not shapes, for the scheme of ztk.
proc vector::view::color {part} {
    set dark [expr {[ztk::style scheme] eq "dark"}]
    return [dict get [expr {$dark
        ? {desk #4a4d54 page #ffffff edge #15171a grid #e6e9ee mark #60a5fa}
        : {desk #d5d8de page #ffffff edge #5b616b grid #edf0f4 mark #2563eb}}] $part]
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
    # Two fingers on a trackpad zoom about the pointer, and so does a
    # pinch (a browser gives it as Control with the wheel). Space with a
    # click and a drag moves the drawing (the hand). A scroll in pixels
    # is <TouchpadScroll>; the wheel of a mouse in a browser is one too.
    # A step of a native wheel is <MouseWheel>: it zooms, and Shift moves
    # the drawing across. Each stops the bindings of the class, which
    # scroll only a canvas with a -scrollregion.
    bind $c <MouseWheel> [list vector::view::wheel $c %D %x %y]
    bind $c <Shift-MouseWheel> [list vector::view::pan $c %D 0]
    bind $c <TouchpadScroll> [list vector::view::touch $c %D %x %y]
    foreach m {Control Alt Shift} {
        bind $c <$m-TouchpadScroll> [list vector::view::touch $c %D %x %y]
    }
    foreach m {Control Alt} {
        bind $c <$m-MouseWheel> [list vector::view::wheel $c %D %x %y]
    }
    hand $c
    # The arrow keys move the selection by one unit, only while the
    # canvas has the focus: in a list or a field they keep their work.
    foreach {key dx dy} {Left -1 0 Right 1 0 Up 0 -1 Down 0 1} {
        bind $c <Key-$key> "[list vector::edit::nudge $dx $dy]; break"
    }
    bind $c <Button-2> [list vector::view::grab2 $c %x %y]
    bind $c <B2-Motion> [list $c scan dragto %x %y 1]
    bind $c <Configure> [list vector::view::follow $c]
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
    # The paper is an artboard on the pasteboard of the desk: white, with
    # an edge of one screen pixel at each zoom.
    $c create rectangle 0 0 $w $h -fill [color page] -outline [color edge] -width 1 -strokescale 0 -tags paper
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

# The window shows the whole page at each new size, until the user
# zooms or moves the drawing; View > Fit starts it again.
proc vector::view::follow {c} {
    variable follow
    if {$follow} { after idle [list vector::view::fit $c] }
}

proc vector::view::fit {c} {
    variable size
    variable follow 1
    lassign $size w h
    set m 24
    $c view box -$m -$m [expr {$w + $m}] [expr {$h + $m}]
}

# Zooms by FACTOR about the window point X Y, or the center.
proc vector::view::zoom {c factor {x ""} {y ""}} {
    variable follow 0
    if {$x eq ""} {
        set x [expr {[winfo width $c] / 2}]
        set y [expr {[winfo height $c] / 2}]
    }
    $c view zoom $factor $x $y
}

# A step of a wheel with Control or Alt: 120 is one step, 1.25 times.
proc vector::view::wheel {c delta x y} {
    zoom $c [expr {pow(1.25, $delta / 120.0)}] $x $y
    return -code break
}

# Moves the drawing by DX DY pixels of the window: a step of a wheel
# (120) is 40 pixels.
proc vector::view::pan {c dx dy} {
    move $c [expr {$dx / 3.0}] [expr {$dy / 3.0}]
    return -code break
}

proc vector::view::move {c dx dy} {
    variable follow 0
    $c scan mark 0 0
    $c scan dragto [expr {round($dx)}] [expr {round($dy)}] 1
}

# A scroll in pixels, from a trackpad or the wheel of a browser: up
# zooms in, 100 pixels for 1.25 times, about the pointer.
proc vector::view::touch {c d x y} {
    lassign [tk::PreciseScrollDeltas $d] dx dy
    if {$dy != 0} { zoom $c [expr {pow(1.25, $dy / 100.0)}] $x $y }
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

# Space and a drag move the drawing, as the hand of a drawing app. The
# tag VectorHand comes first on the canvas, so while Space is down a
# press, a drag, and a release go to the hand and not to the tools and
# the selection. A field for text keeps its Space.
proc vector::view::hand {c} {
    variable hand 0
    if {"VectorHand" ni [bindtags $c]} { bindtags $c [linsert [bindtags $c] 0 VectorHand] }
    bind VectorHand <ButtonPress-1> [list vector::view::grab %W %x %y]
    bind VectorHand <B1-Motion> [list vector::view::drag %W %x %y]
    bind VectorHand <ButtonRelease-1> [list vector::view::drop %W]
    bind . <KeyPress-space> [list vector::view::space $c 1]
    bind . <KeyRelease-space> [list vector::view::space $c 0]
}

proc vector::view::space {c down} {
    variable hand
    set f [focus]
    if {$f ne "" && [winfo class $f] in {Entry TEntry Text Spinbox TSpinbox TCombobox Listbox}} return
    if {$down == ($hand != 0)} return
    set hand $down
    # The cursor of the tool comes back when Space goes up.
    variable cursor
    if {$down} {
        set cursor [$c cget -cursor]
        $c configure -cursor hand2
    } else {
        $c configure -cursor $cursor
    }
}

proc vector::view::grab {c x y} {
    variable hand
    if {!$hand} return
    variable follow 0
    focus $c
    $c scan mark $x $y
    $c configure -cursor fleur
    return -code break
}

proc vector::view::drag {c x y} {
    variable hand
    if {!$hand} return
    $c scan dragto $x $y 1
    return -code break
}

proc vector::view::drop {c} {
    variable hand
    if {!$hand} return
    $c configure -cursor hand2
    return -code break
}

# A press of the middle button starts a move of the drawing.
proc vector::view::grab2 {c x y} {
    variable follow 0
    $c scan mark $x $y
}
