# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The app of tests/web-snapshot.sh: a few widgets, then the answers of
#! ztk::snapshot, ztk::tree, ztk::debug geometry, and a mark and a diff of
#! ztk::debug, in the dict ::out. The test runs it on the desktop and in
#! the web build, and compares the two.
frame .f -width 60 -height 40 -background red
pack .f
button .b -text "Snapshot 1"
pack .b
entry .e
.e insert 0 "Hello web"
pack .e -padx 8 -pady 8
ttk::progressbar .p -value 40
pack .p -fill x
update
set ::out [dict create snap [ztk::snapshot .] snapf [ztk::snapshot .f] tree [ztk::tree .] \
    geometry [ztk::debug geometry .b]]
image create photo shot -data [dict get $::out snapf]
dict set ::out pixel [shot get 10 10]
ztk::debug mark m1
.b configure -text "Snapshot 2"
update
dict set ::out diff [ztk::debug diff m1]
