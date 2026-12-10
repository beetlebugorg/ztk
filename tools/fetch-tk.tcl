# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Downloads one release of the Tk source into the ignored folder
# .tk-src/<tag>. The repository has no copy of Tk. It needs git.
# Use: tclsh tools/fetch-tk.tcl [tag]      (default: core-8-6-16)
# It prints the folder.

set root [file dirname [file dirname [file normalize [info script]]]]
set tag [expr {[llength $argv] > 0 && [lindex $argv 0] ne "" ? [lindex $argv 0] : "core-8-6-16"}]
set dest [file join $root .tk-src $tag]
if {[file isdirectory [file join $dest tests]]} {
    puts $dest
    exit 0
}
file mkdir [file join $root .tk-src]
exec git clone -q --depth 1 --branch $tag -c advice.detachedHead=false \
    https://github.com/tcltk/tk $dest >@ stdout 2>@ stderr
puts $dest
