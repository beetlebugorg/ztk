# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Checks the files that ztk shares with ztcl (tools/shared.sha256): each
# copy must have the SHA-256 of that file. With --remote it also fetches
# each file of ztcl at the commit of tools/shared.sha256, or at the ref
# of the line, and compares it, so a copy that differs from ztcl fails.
# With no flag it needs no network. It needs sha256sum, and curl for --remote.
#
#     tclsh tools/check-shared.tcl [--remote]
# Exit status: 0 when each file passes, 1 at the first file that fails.

cd [file dirname [file dirname [file normalize [info script]]]]

set list tools/shared.sha256
set remote [expr {[lindex $argv 0] eq "--remote"}]
set ch [open $list r]
set data [read $ch]
close $ch
set commit ""
regexp -line -- {^# ztcl commit: *(.*)$} $data -> commit

foreach line [split $data \n] {
    if {[string match #* $line]} continue
    set sum [lindex $line 0]
    set path [lindex $line 1]
    # sha256sum on Windows marks a binary file with a * before its name.
    set path [string trimleft $path *]
    if {$path eq ""} continue
    # A third field is the ref of ztcl for --remote in place of the
    # commit, such as main for a file that must equal the file of ztcl
    # main.
    set ref [lindex $line 2]
    if {$ref eq ""} { set ref $commit }
    set have [lindex [exec sha256sum $path] 0]
    if {$have ne $sum} {
        puts "FAIL $path: SHA-256 $have, and $list has $sum"
        exit 1
    }
    if {$remote} {
        set url "https://raw.githubusercontent.com/beetlebugorg/ztcl/$ref/$path"
        set theirs [lindex [exec curl -fsSL $url | sha256sum] 0]
        if {$theirs ne $sum} {
            puts "FAIL $path: the file of ztcl at $ref has the SHA-256 $theirs"
            exit 1
        }
    }
    puts "ok $path"
}
exit 0
