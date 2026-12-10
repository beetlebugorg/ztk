# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The widget of a picture of the widget reference, for
# tools/ref-looks.tcl and for the live pictures of the search panel of
# the site (docs/site/search-ext.tcl, ztk#1404): `ref::widget F WIDGET
# OPTS STATE` makes the widget F.w with the options OPTS and the state
# STATE ("" for none) in the frame F, packs it, and gives the widgets
# with content the same content in each picture.

namespace eval ::ref {}

# The image and the variables of the pictures.
proc ref::setup {} {
    # The image of the pictures with -image: a blue square with a white center.
    image create photo ::ref::icon -width 16 -height 16
    ::ref::icon put #2563eb -to 2 2 14 14
    ::ref::icon put #ffffff -to 6 6 10 10
    # The variables of the check and radio buttons of the pictures: off is 0,
    # the -offvalue of a checkbutton, so a button with no state flag is clear,
    # and on is 1, so a button is set.
    # The text of the entries is name, and empty shows the -placeholder.
    # The value of the scales is level.
    namespace eval ::ref { variable off 0; variable on 1; variable name {Ada Lovelace}; variable empty {}; variable level 40 }
}

proc ref::widget {f widget opts state} {
    $widget $f.w {*}$opts
    # A look of the widget with no option: the value is a state.
    if {$state ne ""} { $f.w state $state }
    pack $f.w
    # The widgets with content get the same content in each picture.
    switch -- [winfo class $f.w] {
        Listbox {
            set st [$f.w cget -state]
            $f.w configure -state normal
            $f.w insert end Apple Banana Cherry Date Elderberry
            $f.w selection set 1
            $f.w configure -state $st
        }
        Text {
            $f.w insert end "The quick brown fox jumps over the lazy dog.\nA second line."
            $f.w tag add sel 1.4 1.9
        }
        Canvas {
            $f.w create rectangle 10 10 60 45 -fill #93c5fd -outline #2563eb
            $f.w create oval 70 12 105 47 -fill #fde68a -outline #b45309
        }
        TNotebook {
            foreach t {One Two Three} { $f.w add [ttk::frame $f.w.[string tolower $t]] -text $t }
        }
        Treeview {
            $f.w heading #0 -text Name
            if {"size" in [$f.w cget -columns]} { $f.w heading size -text Size }
            set id [$f.w insert {} end -text Fruits -open 1]
            foreach {n z} {Apple small Melon big} { $f.w insert $id end -text $n -values [list $z] }
            $f.w insert {} end -text Nuts
        }
        Panedwindow {
            foreach t {One Two} { $f.w add [label $f.w.[string tolower $t] -text $t -relief solid -borderwidth 1] }
        }
        TPanedwindow {
            foreach t {One Two} { $f.w add [ttk::label $f.w.[string tolower $t] -text $t -relief solid -borderwidth 1 -anchor center] -weight 1 }
        }
    }
    # A scrollbar shows its thumb from 0.2 to 0.6 of the view.
    if {[winfo class $f.w] in {Scrollbar TScrollbar}} {
        # A scrollbar gets a length of 120 along its -orient: ztk requests
        # a length of 4 (#775).
        update idletasks
        pack $f.w -fill both -expand 1
        pack propagate $f 0
        if {[$f.w cget -orient] eq "vertical"} {
            $f configure -width [expr {[winfo reqwidth $f.w] + 16}] -height 136
        } else {
            $f configure -width 136 -height [expr {[winfo reqheight $f.w] + 16}]
        }
        $f.w set 0.2 0.6
    }
    # A separator gets a length of 120 along its -orient: its request is
    # a line with no length.
    if {[winfo class $f.w] eq "TSeparator"} {
        pack propagate $f 0
        if {[$f.w cget -orient] eq "vertical"} {
            pack $f.w -fill y -expand 1
            $f configure -width 24 -height 136
        } else {
            pack $f.w -fill x -expand 1
            $f configure -width 136 -height 24
        }
    }
}
ref::setup
