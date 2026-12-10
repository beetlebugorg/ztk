# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Widgets in the title bar of the window, as the unified toolbar of macOS:
# ztk::titlebar gives a frame in the bar, and pack, grid, and flex work in
# it. The empty part of the bar moves the window, and a double click there
# zooms it. docs/commands/titlebar.md shows it. Run it on macOS:
#
#   ztk examples/titlebar.tcl
wm title . Mail
wm geometry . 640x360
set tb [ztk::titlebar .]
ttk::checkbutton $tb.sync -text Sync -style Switch.TCheckbutton -variable sync
ttk::label $tb.title -text Inbox -font {-size 13 -weight bold}
ttk::button $tb.new -text "New message" -command {.list insert 0 "A new message"}
pack $tb.title -side left -padx 8
pack $tb.new -side right -padx 8
pack $tb.sync -side right -padx 8
set sync 1

listbox .list -borderwidth 0 -highlightthickness 0
foreach m {"Lunch on Friday?" "The plan for the garden" "Photos from the trip" "Your order is on its way"} {
    .list insert end $m
}
pack .list -fill both -expand 1
