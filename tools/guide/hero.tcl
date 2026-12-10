# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Draws the sample settings window of the cover, light and dark, into
# GUIDEDIR/out/hero-light.png and hero-dark.png.
# Run: ztk --headless --scale 3 hero.tcl GUIDEDIR
set dir [lindex $argv 0]
source [file join $dir spec.tcl]

namespace eval hero {}

proc hero::cls {w args} {
    ztk::class $w add {*}$args
    return $w
}

proc hero::setup {} {
    # A picture shows a state, not a move: no transitions, no fades.
    ztk::animate reduce 1
    set f [open [file join $::dir .. .. src themes ember.css]]
    ztk::style add [read $f]
    close $f
    . configure -padx 20 -pady 20
}

# The panel, and its folder tab: a label in a frame that draws the ring.
# The tab goes from the real boxes: its left edge space.5 in from the
# panel, its bottom 1 px over the line of the panel, as a notebook draws it.
proc hero::panel {} {
    frame .p -padx 20 -pady 18
    cls .p panel
    pack .p -fill both -expand 1 -pady {34 0}
    frame .tabw
    cls .tabw tabw
    cls [label .tabw.tab -text "Settings"] tab
    pack .tabw.tab -padx {4 4} -pady {4 0}
    update idletasks
    place .tabw -in .p -x 0 -y 0 -anchor sw
    update
    set dx [expr {([winfo rootx .p] + [dict get $::spec::space 5]) - [winfo rootx .tabw.tab]}]
    set dy [expr {([winfo rooty .p] + 1) - ([winfo rooty .tabw.tab] + [winfo height .tabw.tab])}]
    place .tabw -in .p -x $dx -y $dy -anchor sw
    update
    return .p
}

# The widgets of the form, in the panel P.
proc hero::form {p} {
    cls [label $p.h1 -text "Account"] h
    cls [label $p.ln -text "Name"] field
    ttk::entry $p.name -width 30
    $p.name insert 0 "Ada Lovelace"
    cls [label $p.lm -text "Email"] field
    ttk::entry $p.mail -width 30
    $p.mail insert 0 "ada@example.com"
    ttk::checkbutton $p.c1 -text "Send me updates" -variable ::c1
    ttk::checkbutton $p.c2 -text "Show tips" -variable ::c2
    set ::c1 1
    set ::c2 0
    frame $p.r1 -height 1
    cls $p.r1 rule
    cls [label $p.h2 -text "Theme"] h
    frame $p.th
    foreach {k t} {l Light d Dark s System} {
        ttk::radiobutton $p.th.$k -text $t -value $k -variable ::th
        pack $p.th.$k -side left -padx {0 18}
    }
    set ::th s
    ztk::badge $p.b -text "Restart to apply" -tone warning
    frame $p.r2 -height 1
    cls $p.r2 rule
    frame $p.btns
    ttk::button $p.btns.ok -text Save -default active -width 8
    ttk::button $p.btns.cancel -text Cancel -width 8
    pack $p.btns.ok $p.btns.cancel -side right -padx {10 0}
}

# The grid of the form: labels right-aligned beside their fields.
proc hero::layout {p} {
    grid $p.h1 - -sticky w -pady {0 10}
    grid $p.ln $p.name -sticky w -pady 4
    grid $p.lm $p.mail -sticky w -pady 4
    grid configure $p.ln $p.lm -sticky e -padx {0 12}
    grid configure $p.name $p.mail -sticky ew
    grid x $p.c1 -sticky w -pady {10 2}
    grid x $p.c2 -sticky w -pady 2
    grid $p.r1 - -sticky ew -pady 16
    grid $p.h2 - -sticky w -pady {0 10}
    grid $p.th - -sticky w
    grid $p.b - -sticky w -pady {10 0}
    grid $p.r2 - -sticky ew -pady 16
    grid $p.btns - -sticky e
    grid columnconfigure $p 1 -weight 1
    focus $p.mail
}

proc hero::shoot {scheme} {
    ztk::style scheme $scheme
    update; after 300; update
    set f [open [file join $::dir out hero-$scheme.png] wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
}

hero::setup
set p [hero::panel]
hero::form $p
hero::layout $p
foreach scheme {light dark} { hero::shoot $scheme }
exit
