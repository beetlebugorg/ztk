# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The tab strip: the tabs in a row, a + button after the last tab, and a
#! list of all the tabs at the right end when they do not fit.
#!
#! The strip places each tab itself (`place`), so a tab can follow the
#! pointer in a drag and the others move aside. The layout gives each tab
#! the same width: the room of the strip over the number of tabs, between
#! `min` and `max`. When the tabs at `min` are wider than the room, only
#! the tabs that fit show, a window of them around the current tab, and
#! the list button gives each tab.
#!
#! The strip knows nothing of pages. It calls the command `onselect` with
#! the id of a tab that becomes current, and `onclose` before a close.

namespace eval tabs {
    variable bar ""        ;# the frame of the strip
    variable order {}      ;# the ids of the tabs, left to right
    variable current ""    ;# the id of the current tab
    variable next 1        ;# the id of the next new tab
    variable first 0       ;# the index of the first tab that shows
    variable onselect {}   ;# command prefix: a tab became current
    variable onclose {}    ;# command prefix: a tab closes
    variable onnew {}      ;# command prefix: the + button
    variable drag {}       ;# the state of a drag: id, x0, start x
    # The sizes of the strip, in logical pixels.
    variable min 104 max 220 height 30 gap 4 button 28 grip 56
}

# Makes the buttons of the strip in the frame BAR, and lays out the tabs
# at each change of its size.
proc tabs::init {bar args} {
    variable height
    dict with args {}
    set ::tabs::bar $bar
    set ::tabs::onselect $onselect
    set ::tabs::onclose $onclose
    set ::tabs::onnew $onnew
    $bar configure -height [expr {$height + 8}]
    button $bar.new -image [icons::of plus] -command {{*}$::tabs::onnew} -takefocus 0
    ztk::class $bar.new add flat tab-button
    ztk::tooltip $bar.new "New tab"
    menubutton $bar.all -image [icons::of down] -menu $bar.all.m -takefocus 0
    ztk::class $bar.all add flat tab-button
    ztk::tooltip $bar.all "All tabs"
    menu $bar.all.m -tearoff 0 -postcommand tabs::fillList
    bind $bar <Configure> tabs::layout
}

# Adds a tab with the title TITLE after the current one, and makes it
# current when SELECT is 1. Gives its id.
proc tabs::add {title {select 1}} {
    variable bar
    variable order
    variable current
    variable next
    set id $next
    incr next
    set w $bar.t$id
    frame $w
    ztk::class $w add tab
    label $w.title -text $title -anchor w -width 1
    ztk::class $w.title add tab-title
    button $w.close -image [icons::of close-small] -takefocus 0 -command [list tabs::close $id]
    ztk::class $w.close add flat tab-close
    ztk::tooltip $w.close "Close tab"
    pack $w.close -side right -padx {0 4}
    pack $w.title -side left -fill x -expand 1 -padx {10 2}
    # A press on the tab or its title selects it and may start a drag. A
    # middle click closes it, as in each browser.
    foreach part [list $w $w.title] {
        bind $part <ButtonPress-1> [list tabs::press $id %X]
        bind $part <B1-Motion> [list tabs::motion $id %X]
        bind $part <ButtonRelease-1> [list tabs::release $id]
        bind $part <ButtonRelease-2> [list tabs::close $id]
    }
    set at [expr {$current eq "" ? [llength $order] : [lsearch $order $current] + 1}]
    set order [linsert $order $at $id]
    if {$select} { select $id } else { layout }
    return $id
}

# Makes tab ID current.
proc tabs::select {id} {
    variable bar
    variable current
    if {$current ne "" && [winfo exists $bar.t$current]} { ztk::class $bar.t$current remove current }
    set current $id
    ztk::class $bar.t$id add current
    layout
    {*}$::tabs::onselect $id
}

proc tabs::title {id text} {
    variable bar
    $bar.t$id.title configure -text $text
}

# Closes tab ID. The tab at its right becomes current, or the one at its
# left for the last tab. The last tab of the window does not close: it
# shows the start page again.
proc tabs::close {id} {
    variable bar
    variable order
    variable current
    set i [lsearch $order $id]
    if {$i < 0} return
    {*}$::tabs::onclose $id
    if {[llength $order] == 1} { {*}$::tabs::onnew; set i 0 }
    set order [lreplace $order $i $i]
    destroy $bar.t$id
    if {$current eq $id} {
        set current ""
        select [lindex $order [expr {min($i, [llength $order] - 1)}]]
    } else {
        layout
    }
}

# ---- the layout ----

# The width of each tab and the indexes of the tabs that show.
proc tabs::metrics {} {
    variable bar
    variable order
    variable current
    variable first
    variable min
    variable max
    variable button
    variable grip
    set n [llength $order]
    # The room of the tabs: the strip less the + button and, at the right,
    # an empty part that moves the window when the strip is the title bar.
    set room [expr {[winfo width $bar] - $button - $grip}]
    set fit [expr {max(1, $room / $min)}]
    set over [expr {$n > $fit}]
    if {$over} {
        set room [expr {$room - $button}]
        set fit [expr {max(1, $room / $min)}]
        # Keep the current tab in the window of tabs that show.
        set c [lsearch $order $current]
        if {$c < $first} { set first $c }
        if {$c >= $first + $fit} { set first [expr {$c - $fit + 1}] }
        set first [expr {max(0, min($first, $n - $fit))}]
        set shown $fit
    } else {
        set first 0
        set shown $n
    }
    set width [expr {min($max, max($min, $room / max(1, $shown)))}]
    list $width $first [expr {$first + $shown - 1}] $over
}

# Places each tab, the + button, and the list button.
proc tabs::layout {} {
    variable bar
    variable order
    variable height
    variable gap
    variable button
    variable drag
    if {$bar eq "" || ![winfo exists $bar]} return
    lassign [metrics] width i0 i1 over
    set y [expr {([winfo height $bar] - $height) / 2}]
    set x 0
    foreach id $order i [lseq [llength $order]] {
        set w $bar.t$id
        if {$i < $i0 || $i > $i1} { place forget $w; continue }
        # The tab in a drag follows the pointer (tabs::motion).
        if {[lindex $drag 0] ne $id || ![lindex $drag 3]} {
            place $w -x $x -y $y -width [expr {$width - $gap}] -height $height
        }
        incr x $width
    }
    place $bar.new -x $x -y $y -width $button -height $height
    if {$over} {
        place $bar.all -relx 1 -x [expr {-$button}] -y $y -width $button -height $height
    } else {
        place forget $bar.all
    }
}

# The menu of the list button: each tab, the current one checked.
proc tabs::fillList {} {
    variable bar
    variable order
    variable current
    set m $bar.all.m
    $m delete 0 end
    foreach id $order {
        $m add radiobutton -label [$bar.t$id.title cget -text] -value $id \
            -variable ::tabs::current -command [list tabs::select $id]
    }
}

# ---- a drag to reorder ----

proc tabs::press {id X} {
    variable drag
    variable bar
    if {$id ne $::tabs::current} { select $id }
    set drag [list $id $X [winfo x $bar.t$id] 0]
}

# The tab follows the pointer after it moves 4 pixels. Its index in the
# order is the slot under its middle, so the other tabs move aside as it
# passes their middle.
proc tabs::motion {id X} {
    variable drag
    variable bar
    variable order
    lassign $drag did X0 x0 moving
    if {$did ne $id} return
    set dx [expr {$X - $X0}]
    if {!$moving && abs($dx) < 4} return
    lset drag 3 1
    lassign [metrics] width i0 i1
    set w $bar.t$id
    set x [expr {max(0, min($x0 + $dx, ($i1 - $i0) * $width))}]
    place $w -x $x
    raise $w
    set slot [expr {$i0 + int(($x + $width / 2.0) / $width)}]
    set slot [expr {max($i0, min($slot, $i1))}]
    set i [lsearch $order $id]
    if {$slot != $i} {
        set order [linsert [lreplace $order $i $i] $slot $id]
        layout
    }
}

proc tabs::release {id} {
    variable drag
    set drag {}
    layout
}
