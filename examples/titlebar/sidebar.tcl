# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A sidebar that goes up under the window buttons, as in Finder: the title
# bar shows the content under it and hides the title, and the sidebar pads
# its top by the height that ztk::mac::titlebar gives.
# docs/commands/mac/titlebar.md shows it. Off macOS the sidebar starts at the
# top. Run: ztk examples/titlebar/sidebar.tcl
wm title . Notes
wm geometry . 640x300
if {[ztk::has mac]} {
    set top [ztk::mac::titlebar . -transparent 1 -fullsize 1 -title 0]
} else {
    set top 0
}
# The sidebar has the color of the window and the note the color of a
# field, each up to the top edge, so the two follow the light and the
# dark scheme. The first line of each starts below the window buttons.
frame .side
listbox .side.list -width 18 -borderwidth 0 -highlightthickness 0 -activestyle none
foreach name {"All notes" Garden Trips Recipes} { .side.list insert end $name }
.side.list selection set 0
pack .side.list -fill both -expand 1 -padx 8 -pady [list [expr {$top + 8}] 0]
pack .side -side left -fill y
text .note -font TkDefaultFont -borderwidth 0 -highlightthickness 0 -padx 16 -pady 12 -wrap word
.note insert end "Tomatoes along the south fence.\nBeans on the old trellis."
.note tag add first 1.0 1.end
.note tag configure first -spacing1 $top
pack .note -fill both -expand 1
proc sideColor {} {
    set bg [. cget -background]
    .side configure -background $bg
    .side.list configure -background $bg
}
sideColor
bind . <<SchemeChanged>> sideColor
