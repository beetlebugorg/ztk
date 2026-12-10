# Runs TkDiff 5.7 on two small text files, and uses it as a person does:
# the window shows the two files side by side with the grid of its text
# widgets (wm grid), the map beside the scroll bar shows the 3 differences,
# a resize of the window redraws the map once, and the key n moves to the
# next difference. TkDiff has the GPL, so this script only runs it and
# reads its widgets and its state at run time.
# Use: ztk --headless --windowingsystem x11 --tcl 8.6 --allow package,clock,event,env,exec tests/apps/tkdiff.tcl SRC WORK ?SHOTS?
# SRC is the folder of the TkDiff release (tkdiff-5-7). WORK is an empty
# folder for the two files.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

source [file join [file dirname [info script]] lib.tcl]
lassign $argv src work app::shots

cd $work
set f [open old.txt w]
chan puts $f [join {alpha beta gamma delta epsilon zeta eta theta} \n]
close $f
set f [open new.txt w]
chan puts $f [join {alpha BETA gamma delta epsilon zeta ETA theta iota} \n]
close $f
set argv [list old.txt new.txt]
set argc 2

# Each call of the procedure of the map that answers a change of the
# size of its canvas (its -yscrollcommand). A loop of <Configure> or of
# the scroll command calls it without end.
set ::mapCalls 0
app::try "TkDiff starts" {
    uplevel #0 [list source [file join $src tkdiff]]
}
rename ::map-resize ::app::mapResize
proc ::map-resize {args} {
    incr ::mapCalls
    ::app::mapResize {*}$args
}
app::settle 1500

app::check [expr {[llength [wm grid .]] == 4}] "the window has a grid: [wm grid .]"
app::check [expr {[llength $::g(diff)] == 3}] "TkDiff finds 3 differences: [llength $::g(diff)]"
set left [$::w(LeftText) get 1.0 end]
set right [$::w(RightText) get 1.0 end]
app::check [expr {[string match *beta* $left] && [string match *BETA* $right]}] "the texts show the two files"
app::check [expr {$::g(mapheight) > 10}] "the map has a height: $::g(mapheight)"

# The map calls no procedure while the window stays the same.
set ::mapCalls 0
app::settle 1000
app::check [expr {$::mapCalls == 0}] "the map is still in a window that does not change: $::mapCalls calls"
app::shot . tkdiff

# A resize redraws the map at the new height, a few times at most.
set h0 $::g(mapheight)
lassign [split [wm geometry .] x+] gw gh
wm geometry . ${gw}x[expr {$gh + 10}]
app::settle 1000
app::check [expr {$::mapCalls > 0 && $::mapCalls < 10}] "a resize redraws the map: $::mapCalls calls"
app::check [expr {$::g(mapheight) > $h0}] "the map is taller after the resize: $h0 to $::g(mapheight)"

# The key n moves to the next difference.
set before $::g(pos)
focus $::w(LeftText)
app::key . n
app::settle 300
app::check [expr {$::g(pos) != $before}] "the key n moves to the next difference: $before to $::g(pos)"
app::shot . tkdiff-next
app::noErrors "TkDiff"
app::done
