# Draws the pictures of the widget reference: the `look` items of
# docs/reference/NAME.tcl, as `tools/refdoc.tcl looks` lists them. Each
# picture is the widget with its options in a ttk::frame with a padding
# of 8, drawn with ztk::snapshot, in the file FILE-SCHEME.png under OUT.
# It also draws the picture WIDGET/default of each widget for the search.
#
#   ztk --headless --scale 2 ?--dark? --allow file,channels,event tools/ref-looks.tcl LOOKS OUT SCHEME
#
# tools/site-prepare.tcl runs it two times, for light and for dark.
# Copyright (c) 2026 Jeremy Collins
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
# The slug, the widget, and the options of each picture WIDGET/default,
# one list a line, in defaults.txt next to OUT: the search panel of the
# site draws the same widgets live (docs/site/search-ext.tcl).
set fh [open [file join [file dirname $out] defaults.txt] w]
foreach d $defaults {
    puts $fh [list [file dirname [dict get $d file]] [list [dict get $d widget] [dict get $d with]]]
}
close $fh

# The image, the variables, and the content of the widgets.
source [file join [file dirname [info script]] .. docs site ref-widget.tcl]

foreach item $items {
    set path [file join $out "[dict get $item file]-$scheme.png"]
    file mkdir [file dirname $path]
    destroy .f
    ttk::frame .f -padding 8
    pack .f
    set opts [dict get $item with]
    set option [dict get $item option]
    if {$option ne ""} { lappend opts $option [dict get $item value] }
    # A look of the widget with no option: the value is a state.
    ref::widget .f [dict get $item widget] $opts [expr {$option eq "" ? [dict get $item value] : ""}]
    # The thumb of a scrollbar of the modern theme shows for a time after
    # a scroll and fades in, so the picture waits 400 ms.
    if {[winfo class .f.w] in {Scrollbar TScrollbar}} {
        set ::ref::shown 0
        after 400 {set ::ref::shown 1}
        vwait ::ref::shown
    }
    set fh [open $path wb]
    puts -nonewline $fh [binary decode base64 [ztk::snapshot .f]]
    close $fh
}
exit
