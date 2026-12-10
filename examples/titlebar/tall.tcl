# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A taller title bar: the padding of the flex container makes the bar
# taller than the title bar of the system, and the window buttons go to the middle of it. ztk::flex puts a
# switch of views between a label and a button, with two spacers that
# grow.
# docs/commands/titlebar.md shows it. Run: ztk examples/titlebar/tall.tcl
wm title . Photos
wm geometry . 656x300
set tb [ztk::titlebar .]
ttk::label $tb.title -text Library -font {-size 15 -weight bold}
ttk::frame $tb.views
foreach v {Days Months Years} {
    ttk::radiobutton $tb.views.[string tolower $v] -text $v -value $v -variable view -style Toolbutton
    pack $tb.views.[string tolower $v] -side left
}
set view Months
ttk::button $tb.import -text Import -style Accent.TButton
ttk::frame $tb.left
ttk::frame $tb.right
ztk::flex container $tb -align center -padding {10 12} -gap 12
ztk::flex $tb.title
ztk::flex $tb.left -grow 1
ztk::flex $tb.views
ztk::flex $tb.right -grow 1
ztk::flex $tb.import

canvas .grid -highlightthickness 0
pack .grid -fill both -expand 1
foreach {x y c} {16 16 #c8a27a 176 16 #7a9cc8 336 16 #8fbf7a 496 16 #d9b75c 16 136 #b98ac8 176 136 #c87a7a 336 136 #7ac8bd 496 136 #a0a0a0} {
    .grid create rectangle $x $y [expr {$x + 144}] [expr {$y + 104}] -fill $c -outline ""
}
