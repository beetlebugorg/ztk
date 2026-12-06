# Draws the pictures of the widget reference: the `look` items of
# docs/reference/NAME.tcl, as `tools/refdoc.tcl looks` lists them. Each
# picture is the widget with its options in a ttk::frame with a padding
# of 8, drawn with ztk::snapshot, in the file FILE-SCHEME.png under OUT.
# It also draws the picture WIDGET/default of each widget for the search.
#
#   ztk --headless --scale 2 ?--dark? --allow file,channels,event tools/ref-looks.tcl LOOKS OUT SCHEME
#
# tools/build-docs.py runs it two times, for light and for dark.
# SPDX-License-Identifier: BSD-2-Clause

lassign $argv looks out scheme
set fh [open $looks r]
fconfigure $fh -encoding utf-8
set items [split [string trim [read $fh]] "\n"]
close $fh

# The picture of each widget with no option of its own, in the file
# WIDGET/default-SCHEME.png: the widget with the options of `-with` of its
# first look. The search of the site shows it beside the result of the
# widget command.
set seen {}
set defaults {}
foreach item $items {
    set dir [file dirname [dict get $item file]]
    if {$dir in $seen} { continue }
    lappend seen $dir
    lappend defaults [dict create file $dir/default widget [dict get $item widget] option "" value "" with [dict get $item with]]
}
set items [concat $items $defaults]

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

foreach item $items {
    set path [file join $out "[dict get $item file]-$scheme.png"]
    file mkdir [file dirname $path]
    destroy .f
    ttk::frame .f -padding 8
    pack .f
    set opts [dict get $item with]
    set option [dict get $item option]
    if {$option ne ""} { lappend opts $option [dict get $item value] }
    [dict get $item widget] .f.w {*}$opts
    # A look of the widget with no option: the value is a state.
    if {$option eq "" && [dict get $item value] ne ""} { .f.w state [dict get $item value] }
    pack .f.w
    # The widgets with content get the same content in each picture.
    switch -- [winfo class .f.w] {
        Listbox {
            set st [.f.w cget -state]
            .f.w configure -state normal
            .f.w insert end Apple Banana Cherry Date Elderberry
            .f.w selection set 1
            .f.w configure -state $st
        }
        Text {
            .f.w insert end "The quick brown fox jumps over the lazy dog.\nA second line."
            .f.w tag add sel 1.4 1.9
        }
        Canvas {
            .f.w create rectangle 10 10 60 45 -fill #93c5fd -outline #2563eb
            .f.w create oval 70 12 105 47 -fill #fde68a -outline #b45309
        }
        TNotebook {
            foreach t {One Two Three} { .f.w add [ttk::frame .f.w.[string tolower $t]] -text $t }
        }
        Treeview {
            .f.w heading #0 -text Name
            if {"size" in [.f.w cget -columns]} { .f.w heading size -text Size }
            set id [.f.w insert {} end -text Fruits -open 1]
            foreach {n z} {Apple small Melon big} { .f.w insert $id end -text $n -values [list $z] }
            .f.w insert {} end -text Nuts
        }
        Panedwindow {
            foreach t {One Two} { .f.w add [label .f.w.[string tolower $t] -text $t -relief solid -borderwidth 1] }
        }
        TPanedwindow {
            foreach t {One Two} { .f.w add [ttk::label .f.w.[string tolower $t] -text $t -relief solid -borderwidth 1 -anchor center] -weight 1 }
        }
    }
    # A scrollbar shows its thumb from 0.2 to 0.6 of the view. The thumb
    # of the modern theme shows for a time after a scroll and fades in, so
    # the picture waits 400 ms.
    if {[winfo class .f.w] in {Scrollbar TScrollbar}} {
        # A scrollbar gets a length of 120 along its -orient: ztk requests
        # a length of 4 (#775).
        update idletasks
        pack .f.w -fill both -expand 1
        pack propagate .f 0
        if {[.f.w cget -orient] eq "vertical"} {
            .f configure -width [expr {[winfo reqwidth .f.w] + 16}] -height 136
        } else {
            .f configure -width 136 -height [expr {[winfo reqheight .f.w] + 16}]
        }
        .f.w set 0.2 0.6
        set ::ref::shown 0
        after 400 {set ::ref::shown 1}
        vwait ::ref::shown
    }
    # A separator gets a length of 120 along its -orient: its request is
    # a line with no length.
    if {[winfo class .f.w] eq "TSeparator"} {
        pack propagate .f 0
        if {[.f.w cget -orient] eq "vertical"} {
            pack .f.w -fill y -expand 1
            .f configure -width 24 -height 136
        } else {
            pack .f.w -fill x -expand 1
            .f configure -width 136 -height 24
        }
    }
    set fh [open $path wb]
    puts -nonewline $fh [binary decode base64 [ztk::snapshot .f]]
    close $fh
}
exit
