# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! An app for tests/web-check.sh: each part that the web build does not
#! have, at a known line, and an error in a timer that only the run of the
#! check finds.
set here [file dirname [info script]]
source [file join $here lib/util.tcl]
proc load {} {
    set f [open [file join $::here data.txt] w]
    if {[info exists ::data]} {
        return $::data
    } else {
        return [glob -directory $::here *.txt]
    }
}
label .l -text "open the file"
pack .l
after 100 go
