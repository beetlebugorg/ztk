# The window: the tool column at the left, the canvas, the properties
# panel at the right, and the console at the bottom. A paned window holds
# the canvas and the panel, so a drag of its sash gives the canvas room.
# On a small screen, such as a phone, the window starts with the canvas
# only; the View menu shows the panel and the console.
namespace eval vector::window {
    variable tool select
    variable console .con
    variable show       ;# panel, console: 1 when the part is in the window
}

proc vector::window::create {} {
    variable console
    variable show
    set small [expr {[winfo screenwidth .] < 900 || [winfo screenheight .] < 560}]
    array set show [list panel [expr {!$small}] console [expr {!$small}]]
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
    vector::panel::create .props
    .main add $::vector::c -stretch always -minsize 240
    pack .main -side top -fill both -expand 1
    apply
    if {$small} {
        wm geometry . [winfo screenwidth .]x[winfo screenheight .]
    } else {
        wm geometry . 960x680
    }
}

# Shows or hides the panel and the console, as `show` says.
proc vector::window::apply {} {
    variable show
    variable console
    set in [expr {".props" in [.main panes]}]
    if {$show(panel) && !$in} {
        .main add .props -stretch never -minsize 180
    } elseif {!$show(panel) && $in} {
        .main forget .props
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
