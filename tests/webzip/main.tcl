# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! An app for tests/web-zip.sh: it sources a file of the app, loads its
#! style sheet, shows the rows of its data, and reads the lines of a note
#! with open and gets (ztk#1047). The note has a CR LF.
set here [file dirname [info script]]
source [file join $here lib/data.tcl]
ztk::style load app.css
label .title -text "Hangar $::hangar"
ztk::class .title add big
pack .title -pady 8
foreach row $::rows {
    label .r[incr n] -text $row
    pack .r$n -anchor w -padx 12
}
set f [open [file join $here lib/note.txt]]
while {[gets $f line] >= 0} { lappend note $line }
close $f
puts "web-zip: rows [llength $::rows], note [join $note |]"
