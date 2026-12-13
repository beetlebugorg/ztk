# The tools. Select is `ztk::canvas select`: a click, Shift, the marquee,
# the handles that scale, the round handle that turns, the groups, and a
# move that snaps. The drawing tools bind the canvas itself; its bindings
# run before the bind tag of the selection, and `break` keeps a press
# of a drawing tool from selecting.
namespace eval vector::tools {
    variable tool select
    # The tools in the order of the palette: name, label, and key.
    variable list {
        select Select V
        rect Rectangle R
        ellipse Ellipse E
        line Line L
        polyline Polyline P
        polygon Polygon G
        free Freehand F
        text Text T
    }
    variable pts {}      ;# the points of the shape that the user draws
    variable start {}    ;# the first point of a drag
}

proc vector::tools::attach {c} {
    ztk::canvas select $c -rotate 1 -groups group:* \
        -snap {-smart {edge center gap}} -command vector::panel::sync
    # The order of the tags: the hand of Space first, then the tools, then
    # the selection. A tool that draws stops the event, so the selection
    # does not also move the shape under the pointer.
    set rest [lmap t [bindtags $c] { if {$t in [list VectorHand ZtkCanvasSelect $c]} continue; set t }]
    bindtags $c [list VectorHand $c ZtkCanvasSelect {*}$rest]
    bind $c <ButtonPress-1> "[list vector::tools::press $c %x %y]; vector::tools::own"
    bind $c <B1-Motion> "[list vector::tools::motion $c %x %y]; vector::tools::own"
    bind $c <ButtonRelease-1> "[list vector::tools::release $c %x %y]; vector::tools::own"
    bind $c <Motion> [list vector::tools::hover $c %x %y]
    bind $c <Double-Button-1> [list vector::tools::finish $c]
    bind $c <Return> [list vector::tools::finish $c]
    bind $c <Escape> [list vector::tools::cancel $c]
}

# Stops the event for the selection while a tool that draws is on.
proc vector::tools::own {} {
    variable tool
    if {$tool ne "select"} { return -code break }
}

# Changes the tool; a shape in progress goes away.
proc vector::tools::use {c name} {
    variable tool
    cancel $c
    set tool $name
    $c configure -cursor [expr {$name eq "select" ? "" : "crosshair"}]
}

proc vector::tools::press {c x y} {
    variable tool
    variable pts
    variable start
    if {$tool eq "select"} return
    focus $c
    lassign [$c view map $x $y] cx cy
    set p [vector::view::snap $c $cx $cy]
    switch -- $tool {
        polyline - polygon {
            # The last point follows the pointer; a press puts it here
            # and starts the next one.
            if {[llength $pts]} { set pts [lrange $pts 0 end-2] }
            lappend pts {*}$p {*}$p
            show $c
        }
        text { textAt $c $x $y $p }
        default {
            set start $p
            set pts [concat $p $p]
        }
    }
    return -code break
}

proc vector::tools::motion {c x y} {
    variable tool
    variable pts
    variable start
    if {$tool eq "select" || ![llength $start]} return
    lassign [$c view map $x $y] cx cy
    if {$tool eq "free"} {
        # Freehand keeps a point each 2 window pixels and does not snap.
        lassign [lrange $pts end-1 end] lx ly
        if {hypot($cx - $lx, $cy - $ly) * [$c view zoom] >= 2} { lappend pts $cx $cy }
    } else {
        set from [expr {$tool eq "line" ? $start : ""}]
        set pts [concat $start [vector::view::snap $c $cx $cy $from]]
    }
    show $c
    return -code break
}

# A polyline and a polygon follow the pointer to the next point.
proc vector::tools::hover {c x y} {
    variable tool
    variable pts
    if {$tool ni {polyline polygon} || ![llength $pts]} return
    lassign [$c view map $x $y] cx cy
    set pts [lreplace $pts end-1 end {*}[vector::view::snap $c $cx $cy [lrange $pts end-3 end-2]]]
    show $c
}

proc vector::tools::release {c x y} {
    variable tool
    variable start
    # The text tool puts its field at the press: the guides of its snap
    # go away here.
    if {$tool eq "text"} { vector::view::guides $c {} }
    if {$tool in {select polyline polygon text}} return
    set start {}
    finish $c
    return -code break
}

# The outline of the shape so far.
proc vector::tools::show {c} {
    variable tool
    variable pts
    set mark [vector::view::color mark]
    switch -- $tool {
        rect { vector::view::sketch $c rectangle [box $pts] -outline $mark -dash {4 3} -strokescale 0 }
        ellipse { vector::view::sketch $c oval [box $pts] -outline $mark -dash {4 3} -strokescale 0 }
        default { vector::view::sketch $c line $pts -fill $mark -width 1.5 -strokescale 0 }
    }
}

# The box of two corners, from the smaller x and y.
proc vector::tools::box {xy} {
    lassign $xy x0 y0 x1 y1
    return [list [expr {min($x0, $x1)}] [expr {min($y0, $y1)}] [expr {max($x0, $x1)}] [expr {max($y0, $y1)}]]
}

# Makes the shape of the points, as one step of the history.
proc vector::tools::finish {c} {
    variable tool
    variable pts
    set xy $pts
    cancel $c
    if {$tool in {polyline polygon}} {
        # The point that follows the pointer is the last one, and the press
        # of a double click adds the last point again.
        set xy [lrange $xy 0 end-2]
        if {[lrange $xy end-3 end-2] eq [lrange $xy end-1 end]} { set xy [lrange $xy 0 end-2] }
        if {[llength $xy] < ($tool eq "polygon" ? 6 : 4)} return
    } elseif {$tool in {rect ellipse line}} {
        if {$tool ne "line"} { set xy [box $xy] }
        lassign $xy x0 y0 x1 y1
        if {abs($x1 - $x0) < 1 && abs($y1 - $y0) < 1} return
    } elseif {[llength $xy] < 6} {
        return
    }
    add $c $tool $xy
}

# Adds a shape in the style of the panel, selects it, and closes a step.
proc vector::tools::add {c tool xy {text ""}} {
    set id [vector::doc::add $c $tool $xy [vector::panel::style] $text]
    $c history mark "Draw [string totitle $tool]"
    ztk::canvas selection $c set $id
    return $id
}

proc vector::tools::cancel {c} {
    variable pts
    variable start
    set pts {}
    set start {}
    vector::view::clearMarks $c
    textCancel
}

# The text tool: an entry over the canvas at the press, and Return makes
# the text shape at the snapped point P.
proc vector::tools::textAt {c x y p} {
    variable textAt $p
    set e $c.text
    if {![winfo exists $e]} {
        ttk::entry $e -width 18
        bind $e <Return> [list vector::tools::textDone $c]
        bind $e <Escape> [list vector::tools::cancel $c]
    }
    $e delete 0 end
    place $e -x $x -y $y
    focus $e
}

proc vector::tools::textDone {c} {
    variable textAt
    set text [$c.text get]
    textCancel
    focus $c
    if {$text ne ""} { add $c text $textAt $text }
}

proc vector::tools::textCancel {} {
    if {[winfo exists $::vector::c.text]} { place forget $::vector::c.text }
}
