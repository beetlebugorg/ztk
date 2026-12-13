# The dock: a column of panels at one side of the canvas. Each panel has
# a title bar with a button that folds it and a button that closes it. A
# drag of the title bar moves the panel up or down in the dock; a drop
# past the middle of the window moves the dock to that side. The View
# menu opens a closed panel again and puts the dock at the left or the
# right. With no panel open, the dock leaves the window.
#
# A panel is a namespace with `create W`, which makes its controls in the
# frame W (lib/ui/panels/).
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
    variable drag {}     ;# the panel that the user drags, and its target
}

proc vector::dock::create {} {
    variable w
    variable order
    variable titles
    variable makers
    ttk::frame $w -width 220
    ztk::class $w add sidebar
    foreach name $order {
        set p $w.$name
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
            bind $part <B1-Motion> [list vector::dock::move %X %Y]
            bind $part <ButtonRelease-1> [list vector::dock::drop %X]
            $part configure -cursor fleur
        }
    }
    ttk::frame $w.mark -height 2
    ztk::class $w.mark add dropmark
    layout
    return $w
}

# Packs the open panels in their order. The Layers panel takes the room
# that is left.
proc vector::dock::layout {} {
    variable w
    variable order
    variable shown
    variable folded
    foreach name $order { pack forget $w.$name $w.$name.body }
    foreach name $order {
        if {!$shown($name)} continue
        set p $w.$name
        set grow [expr {$name eq "layers" && !$folded($name)}]
        pack $p -side top -fill [expr {$grow ? "both" : "x"}] -expand $grow
        if {!$folded($name)} { pack $p.body -side top -fill both -expand 1 }
        $p.head.fold configure -text [expr {$folded($name) ? "▸" : "▾"}]
    }
    vector::window::apply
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
    layout
}

proc vector::dock::close {name} {
    variable shown
    set shown($name) 0
    layout
}

# A press on a title bar starts a drag of the panel.
proc vector::dock::grab {name y} {
    variable drag [list $name ""]
}

# The panel goes before the open panel whose middle is below the
# pointer; a line shows the place.
proc vector::dock::move {x y} {
    variable w
    variable order
    variable shown
    variable drag
    if {![llength $drag]} return
    lassign $drag name
    set before ""
    foreach other $order {
        if {!$shown($other) || $other eq $name} continue
        set p $w.$other
        if {$y < [winfo rooty $p] + [winfo height $p] / 2} { set before $other; break }
    }
    set drag [list $name $before]
    if {$before ne ""} {
        place $w.mark -in $w.$before -x 0 -y 0 -relwidth 1
    } else {
        place $w.mark -in $w -x 0 -rely 1 -y -2 -relwidth 1
    }
    raise $w.mark
}

# The drop: the panel takes its new place, and a drop past the middle
# of the window at the other side moves the dock there.
proc vector::dock::drop {x} {
    variable w
    variable order
    variable side
    variable drag
    if {![llength $drag]} return
    lassign $drag name before
    set drag {}
    place forget $w.mark
    set rest [lsearch -all -inline -not -exact $order $name]
    set at [expr {$before eq "" ? [llength $rest] : [lsearch -exact $rest $before]}]
    set order [linsert $rest $at $name]
    set mid [expr {[winfo rootx .] + [winfo width .] / 2}]
    set to [expr {$x < $mid ? "left" : "right"}]
    if {$to ne $side && abs($x - $mid) > [winfo width .] / 4} { set side $to }
    layout
}
