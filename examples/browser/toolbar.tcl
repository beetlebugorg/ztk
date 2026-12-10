# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The toolbar: a row of items that the user can move. Each item has a
#! name, a symbol, a tip, and a command. The address bar is an item too,
#! the one that grows.
#!
#! The layout is the list of names that show, left to right. It comes
#! from the file `toolbar.txt` of `tk appdata` and goes back there after
#! each change, so it stays from one run to the next.
#!
#! In the customize mode the commands do nothing, the toolbar shows a
#! dashed edge, and a palette under it has the items that do not show. A
#! drag moves an item in the row, from the palette into the row, or from
#! the row back to the palette. A thin mark shows where the item goes.

namespace eval toolbar {
    # name  tip  command; the icon of an item has its name (icons.tcl).
    variable items {
        back      Back               nav::back
        forward   Forward            nav::forward
        reload    Reload             nav::reload
        home      Home               {nav::open start}
        address   "Address bar"      {}
        star      "Bookmark page"    app::bookmarkPage
        downloads Downloads          {app::note "No downloads yet."}
        history   History            {app::note "History: the last six pages."}
        share     Share              {app::note "The address is on the clipboard."}
        menu      Menu               toolbar::openMenu
    }
    variable defaults {back forward reload address star downloads menu}
    # The items that cannot go to the palette.
    variable fixed {address menu}
    variable layout {}
    variable bar ""
    variable palette ""
    variable customizing 0
    variable file ""
    variable drag {}
}

proc toolbar::init {bar palette file} {
    variable items
    set ::toolbar::bar $bar
    set ::toolbar::palette $palette
    set ::toolbar::file $file
    ztk::class $bar add toolbar
    foreach {name tip cmd} $items {
        if {$name eq "address"} continue
        button $bar.$name -image [icons::of $name] -takefocus 0 -command [list toolbar::run $name]
        ztk::class $bar.$name add flat tool
        ztk::tooltip $bar.$name $tip
        dragBindings $bar.$name $name
    }
    menu $bar.menu.m -tearoff 0
    # The palette: a hint, the items that do not show, and two buttons.
    ztk::class $palette add palette
    label $palette.hint -text "Drag an item into the toolbar, or back here to remove it."
    ztk::class $palette.hint add hint
    frame $palette.items
    ztk::class $palette.items add palette-items
    button $palette.reset -text "Reset" -command toolbar::reset
    button $palette.done -text "Done" -command {toolbar::customize 0}
    ztk::class $palette.done add primary
    pack $palette.hint -side top -anchor w
    pack $palette.done $palette.reset -side right -padx {8 0}
    pack $palette.items -side left -fill x -expand 1 -pady {8 0}
    set ::toolbar::layout [load]
}

# The address bar joins the toolbar as the item `address`.
proc toolbar::adopt {w} {
    variable bar
    dragBindings $w address
}

proc toolbar::widget {name} {
    variable bar
    return $bar.$name
}

# Packs the items of the layout, left to right. The address bar grows.
proc toolbar::arrange {} {
    variable bar
    variable items
    variable layout
    foreach {name - -} $items { pack forget $bar.$name }
    foreach name $layout {
        if {$name eq "address"} {
            pack $bar.$name -side left -fill x -expand 1 -padx 6
        } else {
            pack $bar.$name -side left -padx 1
        }
    }
    fillPalette
}

proc toolbar::run {name} {
    variable items
    variable customizing
    if {$customizing} return
    foreach {n - cmd} $items { if {$n eq $name} { uplevel #0 $cmd } }
}

# ---- the saved layout ----

proc toolbar::load {} {
    variable defaults
    variable file
    variable items
    variable fixed
    set names [lmap {n - -} $items {set n}]
    if {[catch {
        set f [open $file]
        set saved [string trim [read $f]]
        close $f
    }]} { return $defaults }
    # Keep the known names, and add a fixed item that the file lacks.
    set out [lmap n $saved { expr {$n in $names ? $n : [continue]} }]
    foreach n $fixed { if {$n ni $out} { lappend out $n } }
    return $out
}

proc toolbar::save {} {
    variable file
    variable layout
    catch {
        file mkdir [file dirname $file]
        set f [open $file w]
        puts $f $layout
        close $f
    }
}

proc toolbar::reset {} {
    variable layout $::toolbar::defaults
    arrange
    save
}

# ---- the customize mode ----

proc toolbar::customize {on} {
    variable bar
    variable palette
    variable customizing $on
    if {$on} {
        ztk::class $bar add customizing
        pack $palette -after $bar -fill x
        event generate $bar <<Customize>> -data 1
    } else {
        ztk::class $bar remove customizing
        pack forget $palette
        event generate $bar <<Customize>> -data 0
    }
    fillPalette
}

# The palette shows each item that is not in the layout, with its tip.
proc toolbar::fillPalette {} {
    variable palette
    variable items
    variable layout
    if {$palette eq ""} return
    foreach c [winfo children $palette.items] { destroy $c }
    foreach {name tip -} $items {
        if {$name in $layout} continue
        set w $palette.items.$name
        label $w -text $tip -image [icons::of $name] -compound left
        ztk::class $w add palette-item
        pack $w -side left -padx {0 6}
        dragBindings $w $name
    }
    if {[winfo children $palette.items] eq ""} {
        label $palette.items.none -text "Each item is in the toolbar."
        ztk::class $palette.items.none add hint
        pack $palette.items.none -side left
    }
}

# ---- a drag of an item ----

proc toolbar::dragBindings {w name} {
    bind $w <ButtonPress-1> +[list toolbar::press $name %X %Y]
    bind $w <B1-Motion> +[list toolbar::motion $name %X %Y]
    bind $w <ButtonRelease-1> +[list toolbar::release $name %X %Y]
}

proc toolbar::press {name X Y} {
    variable customizing
    variable drag
    if {!$customizing} return
    set drag [list $name $X $Y 0]
}

# After 4 pixels a ghost of the item follows the pointer, and a mark in
# the toolbar shows the place of a drop there.
proc toolbar::motion {name X Y} {
    variable drag
    variable items
    lassign $drag dn X0 Y0 moving
    if {$dn ne $name} return
    if {!$moving} {
        if {abs($X - $X0) + abs($Y - $Y0) < 4} return
        lset drag 3 1
        # The ghost shows the icon of the item; the address bar, its name.
        if {$name eq "address"} {
            label .ghost -text "Address bar"
        } else {
            label .ghost -image [icons::of $name]
        }
        ztk::class .ghost add ghost
        frame .dropmark -width 2
        ztk::class .dropmark add dropmark
    }
    place .ghost -x [expr {$X - [winfo rootx .] + 8}] -y [expr {$Y - [winfo rooty .] + 8}]
    raise .ghost
    set at [slot $X $Y]
    if {$at eq ""} { place forget .dropmark; return }
    lassign $at - x
    place .dropmark -in $::toolbar::bar -x [expr {$x - 1}] -y 4 -relheight 1 -height -8
    raise .dropmark
}

proc toolbar::release {name X Y} {
    variable drag
    variable layout
    variable fixed
    variable palette
    lassign $drag dn - - moving
    set drag {}
    if {$dn ne $name || !$moving} return
    destroy .ghost .dropmark
    set i [lsearch $layout $name]
    set at [slot $X $Y]
    if {$at ne ""} {
        # A drop in the toolbar: the item goes to the slot. Its own place
        # counts as one slot less when it moves to the right.
        set to [lindex $at 0]
        if {$i >= 0} {
            set layout [lreplace $layout $i $i]
            if {$to > $i} { incr to -1 }
        }
        set layout [linsert $layout $to $name]
    } elseif {$i >= 0 && $name ni $fixed && [inside $palette $X $Y]} {
        set layout [lreplace $layout $i $i]
    } else {
        return
    }
    arrange
    save
}

# The slot of a drop at the pointer: {index x}, the index in the layout
# and the x of the mark in the toolbar, or "" off the toolbar. The slot is
# before the first item whose middle is right of the pointer.
proc toolbar::slot {X Y} {
    variable bar
    variable layout
    if {![inside $bar $X $Y]} return
    set px [expr {$X - [winfo rootx $bar]}]
    set i 0
    foreach name $layout {
        set w $bar.$name
        set left [winfo x $w]
        if {$px < $left + [winfo width $w] / 2} { return [list $i [expr {$left - 1}]] }
        incr i
    }
    set w $bar.[lindex $layout end]
    list $i [expr {[winfo x $w] + [winfo width $w] + 1}]
}

proc toolbar::inside {w X Y} {
    set x [expr {$X - [winfo rootx $w]}]
    set y [expr {$Y - [winfo rooty $w]}]
    expr {[winfo ismapped $w] && $x >= 0 && $y >= 0 && $x < [winfo width $w] && $y < [winfo height $w]}
}

# ---- the menu ----

proc toolbar::openMenu {} {
    variable bar
    set m $bar.menu.m
    $m delete 0 end
    $m add command -label "New tab" -accelerator [app::accel T] -command app::newTab
    $m add command -label "Close tab" -accelerator [app::accel W] -command {tabs::close $::tabs::current}
    $m add separator
    $m add command -label "Customize toolbar…" -command {toolbar::customize 1}
    $m add cascade -label Theme -menu $m.theme
    if {![winfo exists $m.theme]} {
        menu $m.theme -tearoff 0
        foreach s {system light dark} {
            $m.theme add radiobutton -label [string totitle $s] -value $s -variable ::app::scheme -command app::applyScheme
        }
    }
    tk_popup $m [winfo rootx $bar.menu] [expr {[winfo rooty $bar.menu] + [winfo height $bar.menu]}]
}
