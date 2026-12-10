# Checks the options of the widget reference: each option that the real
# widget gives in `configure` has an `option` in its entry of
# docs/reference, and each `option` of an entry is an option of the
# widget. A short name of `configure` (such as -bd for -borderwidth)
# needs no entry. WIDGETS is the list of `tools/refdoc.tcl widgets`.
#
#   ztk --headless --allow file,channels tools/ref-coverage.tcl WIDGETS
#
# It prints each problem and exits with 1 when there is one.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set fh [open [lindex $argv 0] r]
fconfigure $fh -encoding utf-8
set lines [split [string trim [read $fh]] "\n"]
close $fh

set problems {}
set n 0
foreach line $lines {
    lassign $line widget documented
    # A toplevel is a window of its own: the check makes one and removes it.
    if {[catch {$widget .ref} err]} {
        lappend problems "$widget: $err"
        continue
    }
    # `configure -all` of a classic widget lists the options of ztk that
    # Tk lacks too; a bare `configure` lists those of Tk alone. A widget
    # with no -all gives an error or the entry of one option.
    set specs [.ref configure]
    if {![catch {.ref configure -all} all] && [llength [lindex $all 0]] > 1} {
        set specs $all
    }
    set real {}
    foreach spec $specs {
        # A short name has two items: the name and the full name.
        if {[llength $spec] > 2} { lappend real [lindex $spec 0] }
    }
    destroy .ref
    foreach o $real {
        if {$o ni $documented} { lappend problems "$widget: the option $o has no entry in docs/reference" }
    }
    foreach o $documented {
        if {$o ni $real} { lappend problems "$widget: the entry has $o, and the widget has no such option" }
    }
    incr n
}
foreach p $problems { puts $p }
puts "$n widgets, [llength $problems] problems"
exit [expr {[llength $problems] > 0}]
