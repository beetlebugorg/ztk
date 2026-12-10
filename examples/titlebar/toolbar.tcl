# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# A toolbar in the title bar: back and forward, the title, a search
# field, and a button, in the row of the window buttons.
# docs/commands/titlebar.md shows it. Run: ztk examples/titlebar/toolbar.tcl
wm title . Notes
wm geometry . 640x300
set tb [ztk::titlebar .]
ttk::button $tb.back -text \u2039 -width 2 -style Toolbutton
ttk::button $tb.next -text \u203a -width 2 -style Toolbutton
ttk::label $tb.title -text "Garden plan" -font {-size 13 -weight bold}
ttk::entry $tb.find -width 16 -placeholder Search
ttk::button $tb.share -text Share
pack $tb.back $tb.next -side left -padx {6 0}
pack $tb.title -side left -padx 12
pack $tb.share $tb.find -side right -padx {0 8}

text .note -font TkDefaultFont -borderwidth 0 -highlightthickness 0 -padx 16 -pady 12 -wrap word
.note insert end "Tomatoes along the south fence.\nBeans on the old trellis.\nMove the herbs to the pots by the door."
pack .note -fill both -expand 1
