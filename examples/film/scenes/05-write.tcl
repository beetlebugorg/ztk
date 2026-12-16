# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-3-Clause
#
# Scene: 5. Write: a word processor. A concept mock-up: it looks like an app and only
# plays a demo.

proc sceneWrite {} {
    clear
    frame .w -background #eef1f5
    place .w -x 0 -y 0 -width 1280 -height 720
    frame .w.tb -background #ffffff
    pack .w.tb -fill x
    label .w.tb.t -text "ztk Write" -font {Helvetica 15 bold} -background white -foreground #2b579a
    pack .w.tb.t -side left -padx 14 -pady 8
    ttk::combobox .w.tb.f -values {Georgia Helvetica Courier} -width 12
    .w.tb.f set Georgia
    pack .w.tb.f -side left -padx 6
    foreach b {B I U} { ttk::button .w.tb.b$b -text $b -width 3; pack .w.tb.b$b -side left -padx 2 }
    foreach b {Left Center Right} { ttk::button .w.tb.a$b -text $b -width 7; pack .w.tb.a$b -side left -padx 2 }
    frame .w.page -background white -highlightthickness 1 -highlightbackground #d0d5dd
    place .w.page -x 290 -y 70 -width 700 -height 640
    text .w.page.t -wrap word -borderwidth 0 -highlightthickness 0 -font {Georgia 15} -padx 50 -pady 40 -spacing1 4 -spacing3 6
    pack .w.page.t -fill both -expand 1
    .w.page.t tag configure h1 -font {Georgia 30 bold} -foreground #1f2937
    .w.page.t tag configure sub -font {Georgia 15 italic} -foreground #6b7280
    .w.page.t tag configure b -font {Georgia 15 bold}
    .w.page.t tag configure q -lmargin1 30 -lmargin2 30 -foreground #2b579a -font {Georgia 16 italic}
    .w.page.t insert end "The Lamplighter\n" h1 "A short story, written in ztk\n\n" sub
    set ::wtext "Night came early to the hill town. Each lamp along the lane waited, dark and patient, for a flame that only one small traveler carried. "
    writeAnim 0
}
proc writeAnim {i} {
    if {$i < [string length $::wtext]} {
        .w.page.t insert end [string index $::wtext $i]
        later 22 [list writeAnim [incr i]]
    } else {
        .w.page.t insert end "\n\n" {} "\u201cOne lamp is a light. A lane of lamps is a way home.\u201d\n" q "\nShe walked on, and " {} "the town began to glow." b
        .w.tb.bB state pressed
    }
}
