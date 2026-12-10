# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Counts the size of a Tk source tree from its manual pages and tests.
#
# Use: tclsh tools/tk-count.tcl <tk source folder>
#
# It reads the files as text. It runs no code of Tk. The output is one
# table for the manual pages and one table for the test files.

proc slurp {path} {
    set ch [open $path rb]
    set data [encoding convertfrom utf-8 [read $ch]]
    close $ch
    return $data
}

# The count of the lines of a text, with each kind of line break.
proc lineCount {text} {
    set n [llength [regexp -all -indices -inline {\r\n|[\n\r\v\f\x1c\x1d\x1e\u0085  ]} $text]]
    if {[regexp {[^\n\r\v\f\x1c\x1d\x1e\u0085  ]$} $text]} {incr n}
    return $n
}

proc pages {root} {
    set rows {}
    foreach path [lsort [glob -nocomplain -directory [file join $root doc] *.n]] {
        set text [slurp $path]
        # .OP starts one widget-specific option. .SO to .SE lists the
        # standard options that the widget has.
        set own [llength [regexp -all -inline -- {(?w)^\.OP\s+\S+} $text]]
        set std 0
        foreach {block body} [regexp -all -inline -- {(?w)^\.SO(.*?)^\.SE} $text] {
            incr std [regexp -all -- {\\-\w+} $body]
        }
        lappend rows [list [file tail $path] $own $std [lineCount $text]]
    }
    return $rows
}

proc tests {root} {
    set rows {}
    set base [file join $root tests]
    set files [glob -nocomplain -directory $base *.test]
    lappend files {*}[glob -nocomplain -directory [file join $base ttk] *.test]
    foreach path [lsort $files] {
        set text [slurp $path]
        set count [llength [regexp -all -inline -- {(?w)^\s*test\s+\S+} $text]]
        lappend rows [list [string range $path [string length $base/] end] $count [lineCount $text]]
    }
    return $rows
}

proc sum {rows i} {
    set s 0
    foreach r $rows {incr s [lindex $r $i]}
    return $s
}

set root [lindex $argv 0]
set pageRows [pages $root]
puts "| Manual page | Own options | Standard options | Lines |"
puts "|---|---|---|---|"
foreach r $pageRows {
    lassign $r name own std lines
    puts "| `$name` | $own | $std | $lines |"
}
puts "| **[llength $pageRows] pages** | **[sum $pageRows 1]** | **[sum $pageRows 2]** | **[sum $pageRows 3]** |"
puts ""
set testRows [tests $root]
puts "| Test file | Test lines | Lines |"
puts "|---|---|---|"
foreach r $testRows {
    lassign $r name count lines
    puts "| `$name` | $count | $lines |"
}
puts "| **[llength $testRows] files** | **[sum $testRows 1]** | **[sum $testRows 2]** |"
