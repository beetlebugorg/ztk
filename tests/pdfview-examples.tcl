# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Runs each example of ztk::pdfview in `ztk --headless` (ztk#2407): each
# tcl block of docs/widgets/pdfview.md and docs/commands/pdfview.md, and
# examples/pdfview.tcl with its buttons and keys, and examples/gallery.tcl. A block of a page runs
# with lines after it that print its state; a block of the command page
# with a text block after it must print that text. Run it from the top
# of the repo:
#
#   ztk --headless --allow file,channels,exec tests/pdfview-examples.tcl ?ztk?
#
# It prints one line for each example and exits with 1 when one fails.

set ztk [file normalize [expr {[llength $argv] ? [lindex $argv 0] : "zig-out/bin/ztk"}]]
set work [file normalize [file join zig-out pdfview-examples]]
file delete -force $work
file mkdir $work
set failed 0

# The tcl blocks of PAGE, each with the text block after it or "".
proc blocks {page} {
    set f [open $page]
    set lines [split [read $f] \n]
    close $f
    set out {}
    set code ""
    set in ""
    foreach line $lines {
        if {$in eq ""} {
            if {$line eq "```tcl"} { set in tcl; set body {} }
            if {$line eq "```text"} { set in text; set body {} }
        } elseif {$line eq "```"} {
            if {$in eq "tcl"} {
                if {$code ne ""} { lappend out $code "" }
                set code [join $body \n]
            } elseif {$code ne ""} {
                lappend out $code [join $body \n]
                set code ""
            }
            set in ""
        } else {
            lappend body $line
        }
    }
    if {$code ne ""} { lappend out $code "" }
    return $out
}

# Runs SCRIPT with the extra lines CHECK, and compares its output with
# WANT.
proc run {name script check want {grant {}}} {
    global ztk work failed
    set file [file join $work [string map {/ - " " -} $name].tcl]
    set f [open $file w]
    puts $f "$script\nupdate\n$check\nexit 0"
    close $f
    set cmd [list $ztk --headless]
    if {$grant ne ""} { lappend cmd --allow $grant }
    if {[catch {exec {*}$cmd $file 2>@1} out]} {
        puts "FAIL $name: $out"
        incr failed
        return
    }
    set out [string trim [regsub -all -line {^frames: \d+$} $out ""]]
    if {$out ne $want} {
        puts "FAIL $name: got {$out}, want {$want}"
        incr failed
        return
    }
    puts "ok   $name"
}

# The widget page: the first block is the widget example, the second has
# the page label and the buttons.
lassign [blocks docs/widgets/pdfview.md] w1 - w2 - w3 -
run "widgets 1" $w1 {.v page 3; update; puts "[.v pages] [.v page] [focus]"} "3 3 .v"
run "widgets 2" $w2 {
    puts [.bar.n cget -text]
    .bar.next invoke; update; puts [.bar.n cget -text]
    .bar.fit invoke; update; puts [.v cget -zoom]
} "Page 1 of 5\nPage 2 of 5\nfitpage"
# The third block of the widget page reads manual.pdf: it gets the bytes
# of a made document in its place.
set w3 [string map [list {set f [open manual.pdf rb]} {set f [open made.pdf rb]}] $w3]
set made {set m [ztcl::pdf create]; ztcl::pdf page $m 100 100; set fd [open made.pdf wb]; puts -nonewline $fd [ztcl::pdf bytes $m]; close $fd}
set top [pwd]
cd $work
run "widgets 3" "package require ztcl::pdf\n$made\n$w3" {puts [.v pages]} 1 file
cd $top

# The command page: each block with its text, after the synopsis.
set n 0
foreach {code want} [lrange [blocks docs/commands/pdfview.md] 2 end] {
    incr n
    run "commands $n" $code {} $want
}

# The viewer: a sample document, the buttons, the page field, and keys.
set f [open examples/pdfview.tcl]
set viewer [read $f]
close $f
run "examples/pdfview.tcl" $viewer {
    set out [list $pageField [.bar.count cget -text] [.bar.prev instate disabled]]
    .bar.next invoke; update; lappend out $pageField
    event generate . <Right>; update; lappend out $pageField
    focus -force .bar.page; update
    event generate .bar.page <Right>; update; lappend out [.v page]
    set pageField 6; event generate .bar.page <Return>; update
    lappend out [.v page] [.bar.next instate disabled]
    .v configure -zoom 100; update; .bar.in invoke; update; lappend out [.bar.zoom cget -text]
    .bar.width invoke; update; lappend out [.v cget -zoom]
    puts $out
} "1 {of 6} 1 2 3 3 6 1 125% fitwidth"

# The gallery, with its card of ztk::pdfview: it must run with no error.
if {[catch {exec $ztk --headless --exit-after-frames 2 examples/gallery.tcl 2>@1} out]} {
    puts "FAIL examples/gallery.tcl: $out"
    incr failed
} else {
    puts "ok   examples/gallery.tcl"
}

puts [expr {$failed ? "$failed failed" : "all passed"}]
exit [expr {$failed ? 1 : 0}]
