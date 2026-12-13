# The dock: a column of panels at one side of the canvas. Each panel has
# a title bar with a button that folds it and a button that closes it.
# The View menu opens a closed panel again and puts the dock at the left
# or the right. With no panel open, the dock leaves the window.
#
# The panels are in a frame in a canvas, so the column scrolls when it is
# taller than the window: with the scroll bar, the wheel, or two fingers.
# Each panel has a place at a y in that frame, and a change of the places
# glides there in a few frames. A drag of a title bar lifts the panel:
# it follows the pointer, and the other panels glide out of its way. A
# drop past the middle of the window moves the dock to that side.
#
# A panel is a namespace with `create W`, which makes its controls in the
# frame W (lib/ui/panels/). `panel NAME` gives the frame of a panel.
namespace eval vector::dock {
    variable w .dock
    variable side right
    variable order {properties arrange layers}
    variable titles {properties Properties arrange Arrange layers Layers}
    variable makers {properties vector::panel::create arrange vector::arrange::create layers vector::layers::create}
    variable shown
    variable folded
    array set shown {properties 1 arrange 1 layers 1}
    array set folded {properties 0 arrange 0 layers 0}
    variable drag {}     ;# the dragged panel, the y of the pointer in it, and its target index
    variable at          ;# the y of each panel now, while it glides
    variable to          ;# the y where each panel goes
    array set at {}
    array set to {}
    variable gliding ""  ;# the id of the `after` of the glide
}

# The frame of the panel NAME.
proc vector::dock::panel {name} {
    variable w
    return $w.view.in.$name
}

proc vector::dock::create {} {
    variable w
    variable order
    variable titles
    variable makers
    ttk::frame $w -width 220
    ztk::class $w add sidebar
    canvas $w.view -highlightthickness 0 -borderwidth 0 -width 220 -yscrollincrement 1 \
        -yscrollcommand [list vector::dock::bar]
    ztk::class $w.view add sidebar
    ttk::scrollbar $w.sb -orient vertical -command [list $w.view yview] -takefocus 0
    set in [ttk::frame $w.view.in]
    ztk::class $in add sidebar
    $w.view create window 0 0 -window $in -anchor nw -tags in
    pack $w.view -side left -fill both -expand 1
    bind $w.view <Configure> vector::dock::layout
    foreach name $order {
        set p [panel $name]
        ttk::frame $p
        ztk::class $p add panel
        ttk::frame $p.head -padding {10 6 4 6}
        ztk::class $p.head add panelhead
        ttk::label $p.head.title -text [dict get $titles $name]
        ztk::class $p.head.title add heading
        ttk::button $p.head.fold -text ▾ -style Toolbutton -width 2 -command [list vector::dock::fold $name]
        ttk::button $p.head.close -text × -style Toolbutton -width 2 -command [list vector::dock::close $name]
        pack $p.head.close $p.head.fold -side right
        pack $p.head.title -side left
        ttk::frame $p.body -padding {12 4 12 12}
        {*}[dict get $makers $name] $p.body
        pack $p.head -side top -fill x
        foreach part [list $p.head $p.head.title] {
            bind $part <ButtonPress-1> [list vector::dock::grab $name %Y]
            bind $part <B1-Motion> [list vector::dock::move %Y]
            bind $part <ButtonRelease-1> [list vector::dock::drop %X]
            $part configure -cursor fleur
        }
        # A change of the size of a panel moves the panels below it.
        bind $p <Configure> [list after idle vector::dock::layout]
    }
    wheel $w
    bind DockFocus <FocusIn> {vector::dock::reveal %W}
    foreach c [descendants $w.view.in] { bindtags $c [linsert [bindtags $c] end DockFocus] }
    layout
    return $w
}

# The wheel and two fingers scroll the dock over each part of it but the
# parts that scroll on their own: a list and the fields with a value.
proc vector::dock::wheel {top} {
    foreach c [winfo children $top] {
        if {[winfo class $c] ni {Treeview TSpinbox Spinbox TScale Scale TCombobox}} {
            bindtags $c [linsert [bindtags $c] end DockScroll]
            wheel $c
        }
    }
    bind DockScroll <MouseWheel> {vector::dock::scroll [expr {-%D / 3}]}
    bind DockScroll <TouchpadScroll> {
        lassign [tk::PreciseScrollDeltas %D] dx dy
        vector::dock::scroll [expr {-$dy}]
    }
}

proc vector::dock::scroll {pixels} {
    variable w
    if {[lindex [$w.view yview] 0] == 0 && [lindex [$w.view yview] 1] == 1} return
    $w.view yview scroll [expr {round($pixels)}] units
}

# The scroll bar shows only when the panels are taller than the dock.
proc vector::dock::bar {first last} {
    variable w
    $w.sb set $first $last
    if {$first <= 0 && $last >= 1} {
        pack forget $w.sb
    } elseif {![winfo ismapped $w.sb]} {
        pack $w.sb -side right -fill y -before $w.view
    }
}

# The open panels, in their order.
proc vector::dock::showing {} {
    variable order
    variable shown
    lmap name $order { if {$shown($name)} { set name } else continue }
}

# Gives each open panel its place, folds and shows the bodies, and sizes
# the frame and the scroll region. With GLIDE the panels move there in a
# few frames, else at once. The dragged panel keeps its place.
proc vector::dock::layout {{glide 0}} {
    variable w
    variable order
    variable folded
    variable drag
    variable to
    variable at
    if {![winfo exists $w]} return
    set in $w.view.in
    set width [winfo width $w.view]
    if {$width < 2} { set width [winfo reqwidth $w.view] }
    foreach name $order {
        set p [panel $name]
        if {$name ni [showing]} { place forget $p; continue }
        if {$folded($name)} { pack forget $p.body } elseif {![winfo ismapped $p.body]} { pack $p.body -side top -fill both -expand 1 }
        $p.head.fold configure -text [expr {$folded($name) ? "▸" : "▾"}]
    }
    # The order of the slots: in a drag, the dragged panel at its target.
    set names [showing]
    if {[llength $drag]} {
        lassign $drag dragged - target
        set names [linsert [lsearch -all -inline -not -exact $names $dragged] $target $dragged]
    }
    set y 0
    foreach name $names {
        set p [panel $name]
        set to($name) $y
        if {![info exists at($name)] || !$glide || [place info $p] eq ""} { set at($name) $y }
        if {![llength $drag] || $name ne [lindex $drag 0]} {
            place $p -x 0 -y [expr {round($at($name))}] -width $width
        }
        incr y [winfo reqheight $p]
    }
    $in configure -width $width -height [expr {max($y, 1)}]
    $w.view itemconfigure in -width $width -height [expr {max($y, 1)}]
    $w.view configure -scrollregion [list 0 0 $width $y]
    if {$glide} { glide }
    vector::window::apply
}

# One frame of a glide: each panel goes a part of the way to its place.
proc vector::dock::glide {} {
    variable at
    variable to
    variable drag
    variable gliding
    after cancel $gliding
    set more 0
    foreach name [showing] {
        if {[llength $drag] && $name eq [lindex $drag 0]} continue
        set d [expr {$to($name) - $at($name)}]
        if {abs($d) < 0.5} {
            set at($name) $to($name)
        } else {
            set at($name) [expr {$at($name) + $d * 0.35}]
            set more 1
        }
        place configure [panel $name] -y [expr {round($at($name))}]
    }
    if {$more} { set gliding [after 16 vector::dock::glide] }
}

# True when one panel or more is open.
proc vector::dock::any {} {
    variable shown
    foreach name [array names shown] { if {$shown($name)} { return 1 } }
    return 0
}

proc vector::dock::fold {name} {
    variable folded
    set folded($name) [expr {!$folded($name)}]
    layout 1
}

proc vector::dock::close {name} {
    variable shown
    set shown($name) 0
    layout 1
}

# A press on a title bar lifts the panel: it goes above the others, with
# the look of a lifted panel.
proc vector::dock::grab {name y} {
    variable drag
    set p [panel $name]
    set drag [list $name [expr {$y - [winfo rooty $p]}] [lsearch -exact [showing] $name]]
    raise $p
    ztk::class $p add lifted
}

# The panel follows the pointer, and its target is the slot of its
# middle; the other panels glide out of its way.
proc vector::dock::move {y} {
    variable w
    variable drag
    variable at
    variable to
    if {![llength $drag]} return
    lassign $drag name grip target
    set p [panel $name]
    set in $w.view.in
    set top [expr {$y - $grip - [winfo rooty $in]}]
    set top [expr {max(0, min($top, [winfo height $in] - [winfo height $p]))}]
    set at($name) $top
    place configure $p -y [expr {round($top)}]
    # The new slot: the count of the other panels whose middle is above
    # the pointer. A tall panel moves as soon as the pointer passes the
    # middle of its neighbour.
    set mid [expr {$y - [winfo rooty $in]}]
    set slot 0
    set y 0
    foreach other [showing] {
        if {$other eq $name} continue
        set h [winfo reqheight [panel $other]]
        if {$mid > $y + $h / 2.0} { incr slot }
        incr y $h
    }
    if {$slot != $target} {
        set drag [list $name $grip $slot]
        layout 1
    }
}

# The drop: the panel glides into its slot, and a drop past the middle of
# the window at the other side moves the dock there.
proc vector::dock::drop {x} {
    variable order
    variable side
    variable drag
    if {![llength $drag]} return
    lassign $drag name - target
    set drag {}
    ztk::class [panel $name] remove lifted
    set rest [lsearch -all -inline -not -exact $order $name]
    # The slot counts the open panels; the order has the closed ones too.
    set others [lsearch -all -inline -not -exact [showing] $name]
    set at [expr {$target >= [llength $others] ? [llength $rest] : [lsearch -exact $rest [lindex $others $target]]}]
    set order [linsert $rest $at $name]
    set mid [expr {[winfo rootx .] + [winfo width .] / 2}]
    set to [expr {$x < $mid ? "left" : "right"}]
    if {$to ne $side && abs($x - $mid) > [winfo width .] / 4} { set side $to }
    layout 1
}

# The windows inside TOP, at each depth.
proc vector::dock::descendants {top} {
    set out {}
    foreach c [winfo children $top] { lappend out $c {*}[descendants $c] }
    return $out
}

# Scrolls the dock so that the control W, which has the focus now, is in
# view: a Tab to a control below the window shows it.
proc vector::dock::reveal {win} {
    variable w
    if {![winfo exists $win] || ![winfo exists $w.view]} return
    set in $w.view.in
    set h [winfo height $in]
    if {$h < 2} return
    set top [expr {[winfo rooty $win] - [winfo rooty $in]}]
    set bottom [expr {$top + [winfo height $win]}]
    lassign [$w.view yview] f l
    set v0 [expr {$f * $h}]
    set v1 [expr {$l * $h}]
    if {$top < $v0} {
        $w.view yview moveto [expr {max(0.0, ($top - 8) / double($h))}]
    } elseif {$bottom > $v1} {
        $w.view yview moveto [expr {($bottom + 8 - ($v1 - $v0)) / double($h)}]
    }
}
