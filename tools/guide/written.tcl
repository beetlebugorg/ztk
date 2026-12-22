# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks that src/themes/ember.css and docs/site/ember.css are the output of
# theme.tcl from spec.tcl: the rule "written" of check.tcl alone, which needs
# no pictures and no build. It writes no file.
# Run: ztcl --allow file,channels --tclsh tools/guide/written.tcl
set dir [file dirname [file normalize [info script]]]
proc readFile {f} {
    set c [open $f]
    set t [read $c]
    close $c
    return $t
}
set theme_no_write 1
source [file join $dir theme.tcl]
set bad 0
foreach {f want} [list src/themes/ember.css [theme::text] docs/site/ember.css [theme::site]] {
    set have [readFile [file join $dir .. .. $f]]
    if {$have eq $want} { puts "ok $f"; continue }
    set bad 1
    foreach w [split $want \n] h [split $have \n] {
        if {$w ne $h} { puts "FAIL $f: theme.tcl gives \"$w\", the file has \"$h\""; break }
    }
}
if {$bad} { puts "Change tools/guide/spec.tcl, then run tools/guide/theme.tcl: do not edit ember.css by hand." }
exit $bad
