# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The nightly record of the Tk suite (ztk#2327). Only this tool changes
# the records of the suite (docs/dev/tksuite-files.tsv,
# docs/dev/tksuite-tests.tsv, docs/dev/tksuite-open.tsv, and the same
# files of Tk 9.1.0 with the prefix tksuite9-) and the pages that
# `tools/tksuite-bucket.tcl --pages` writes from them. A change does not
# edit these files.
#
#   tclsh tools/tksuite-record.tcl ?-j N?      (after: zig build -Doptimize=ReleaseSafe)
#
# For each suite, the tool runs `tools/tksuite.tcl` into a temp folder
# and compares the result with the record (`tksuite-bucket.tcl
# --compare`). A test that passes in the record and does not pass in the
# run stops the tool, and no file changes: the record only goes up. Then
# it copies the files of the runs into docs/dev/, writes the open tests,
# and writes the pages. The nightly job commits the files.

set j 8
if {[llength $argv] == 2 && [lindex $argv 0] eq "-j"} {
    set j [lindex $argv 1]
} elseif {[llength $argv]} {
    puts stderr "usage: tclsh tools/tksuite-record.tcl ?-j N?"
    exit 2
}
cd [file dirname [file dirname [file normalize [info script]]]]

proc run {args} {
    puts "\$ [join $args]"
    exec {*}$args >@ stdout 2>@ stderr
}

set tmp [file join zig-out tksuite-record]
file delete -force $tmp
file mkdir $tmp
set suites {
    core-8-6-16 tksuite
    core-9-1-0  tksuite9
}
foreach {tag name} $suites {
    run tclsh tools/tksuite.tcl -tag $tag -j $j -o $tmp/$name-files.tsv -p $tmp/$name-tests.tsv
    if {[catch {run tclsh tools/tksuite-bucket.tcl --compare $tmp/$name-tests.tsv docs/dev/$name-tests.tsv}]} {
        puts stderr "tksuite-record: a test of $tag that passed does not pass: the record stays"
        exit 1
    }
}
foreach {tag name} $suites {
    file copy -force $tmp/$name-files.tsv docs/dev/$name-files.tsv
    file copy -force $tmp/$name-tests.tsv docs/dev/$name-tests.tsv
    run tclsh tools/tksuite-bucket.tcl -tag $tag -o docs/dev/$name-open.tsv
}
run tclsh tools/tksuite-bucket.tcl --pages
file delete -force $tmp
puts "tksuite-record: the records and the pages are new"
