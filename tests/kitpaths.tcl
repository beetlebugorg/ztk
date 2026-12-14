# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The check of the load commands of a kit (tools/kitpaths.tcl,
# ztk#2382). It reads a Mach-O made here with a run path of a build
# folder, then each .dylib under DIR, if given.
#
#   tclsh tests/kitpaths.tcl ?DIR?

source [file join [file dirname [info script]] .. tools kitpaths.tcl]
set fail 0

# One load command: CMD, its size, the offset 12 of its string, and the
# string padded to 8 bytes.
proc cmd {type path} {
    set s $path\0
    while {[string length $s] % 8 != 4} {append s \0}
    set size [expr {12 + [string length $s]}]
    return [binary format iuiuiu $type $size 12]$s
}
set cmds [cmd 0xd @rpath/libtk8.6.dylib][cmd 0x8000001c .zig-cache/o/ab][cmd 0x8000001c @loader_path][cmd 0xc /usr/lib/libSystem.B.dylib]
set file [binary format iuiuiuiuiuiuiuiu 0xfeedfacf 0x0100000c 0 6 4 [string length $cmds] 0 0]$cmds

set got [kitpaths::machO $file]
set want {{id @rpath/libtk8.6.dylib} {rpath .zig-cache/o/ab} {rpath @loader_path} {load /usr/lib/libSystem.B.dylib}}
if {$got ne $want} {puts "FAIL: machO gave {$got}, want {$want}"; set fail 1}

set dir [file join [pwd] .kitpaths-test]
file delete -force $dir
file mkdir $dir
set ch [open [file join $dir libtk8.6.dylib] wb]
puts -nonewline $ch $file
close $ch
set got [kitpaths::check $dir]
file delete -force $dir
if {$got ne {{libtk8.6.dylib: rpath .zig-cache/o/ab}}} {puts "FAIL: check gave {$got}"; set fail 1}
if {[kitpaths::machO "not a Mach-O file"] ne ""} {puts "FAIL: machO of text"; set fail 1}

if {$argc > 0} {
    set faults [kitpaths::check [lindex $argv 0]]
    if {[llength $faults]} {puts "FAIL: [join $faults "\nFAIL: "]"; set fail 1}
}
if {!$fail} {puts "kitpaths: ok"}
exit $fail
