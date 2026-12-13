# The window: the tool column at the left, the canvas, the dock of the
# panels at one side (lib/ui/dock.tcl), and the console at the bottom. A
# paned window holds the canvas and the dock, so a drag of its sash gives
# the canvas room. On a small screen, such as a phone, the window starts
# with the canvas only; the View menu opens the panels and the console.
namespace eval vector::window {
    variable tool select
    variable console .con
    variable show       ;# console: 1 when the console is in the window
    variable docked ""  ;# the side of the dock in the paned window, or ""
}

proc vector::window::create {} {
    variable console
    variable show
    set small [expr {[winfo screenwidth .] < 900 || [winfo screenheight .] < 560}]
    array set show [list console [expr {!$small}]]
    if {$small} { foreach name [array names ::vector::dock::shown] { set ::vector::dock::shown($name) 0 } }
    wm title . Vector
    if {!$small} { wm minsize . 640 420 }
    ttk::frame .tools -padding {6 8}
    ztk::class .tools add sidebar
    foreach {name label key} $::vector::tools::list {
        radiobutton .tools.$name -image [vector::icons::get $name] -indicatoron 0 \
            -variable ::vector::window::tool -value $name -command [list vector::window::tool $name]
        ztk::class .tools.$name add tool
        vector::keys::tip .tools.$name tool.$name
        pack .tools.$name -pady 1
    }
    pack .tools -side left -fill y
    pack [ttk::separator .toolsep -orient vertical] -side left -fill y
    vector::console::create $console
    panedwindow .main -sashwidth 4 -showhandle 0
    vector::view::create $::vector::c
    .main add $::vector::c -stretch always -minsize 240
    pack .main -side top -fill both -expand 1
    vector::dock::create
    apply
    if {$small} {
        wm geometry . [winfo screenwidth .]x[winfo screenheight .]
    } else {
        wm geometry . 960x680
    }
}

# Puts the dock at its side, or takes it away when no panel is open, and
# shows or hides the console, as `show` says.
proc vector::window::apply {} {
    variable show
    variable console
    variable docked
    set want [expr {[vector::dock::any] ? $::vector::dock::side : ""}]
    if {$want ne $docked} {
        if {".dock" in [.main panes]} { .main forget .dock }
        if {$want eq "left"} {
            .main add .dock -before $::vector::c -stretch never -minsize 200
        } elseif {$want eq "right"} {
            .main add .dock -stretch never -minsize 200
        }
        set docked $want
    }
    if {$show(console)} {
        pack $console -side bottom -fill x -before .main
    } else {
        pack forget $console
    }
}

# Changes the tool, from the palette or a key.
proc vector::window::tool {name} {
    variable tool $name
    vector::tools::use $::vector::c $name
}
