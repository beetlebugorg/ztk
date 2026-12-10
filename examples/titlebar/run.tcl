# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs one of the title bar examples of this folder: sidebar (the
# default), tall, or toolbar, so that `ztk run NAME` in this folder
# shows it.
set name [expr {[llength $argv] > 0 ? [lindex $argv 0] : "sidebar"}]
if {$name ni {sidebar tall toolbar}} {
    puts stderr "usage: ztk run ?sidebar|tall|toolbar?"
    exit 1
}
set argv [lrange $argv 1 end]
set argc [llength $argv]
source [file join [file dirname [info script]] $name.tcl]
