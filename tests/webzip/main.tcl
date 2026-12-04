# SPDX-License-Identifier: BSD-2-Clause
#! An app for tests/web-zip.sh: it sources a file of the app, loads its
#! style sheet, and shows the rows of its data.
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
puts "web-zip: rows [llength $::rows]"
