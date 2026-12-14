# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The paths of the load commands of a Mach-O library, and the check of a
# kit: each run path, each library to load, and the name of the library
# must be a path of the loader (@loader_path, @executable_path, @rpath)
# or of the system (/usr/lib, /System). A path of the build folder is
# a fault (ztk#2382). The parser reads the 64-bit Mach-O header of
# <mach-o/loader.h>: the magic, the count of load commands, and then each
# command with its type, its size, and the offset of its string.

namespace eval kitpaths {}

# Each {KIND PATH} of the load commands of the Mach-O file in BYTES.
# KIND is rpath, load, or id. A file that is no 64-bit Mach-O gives {}.
proc kitpaths::machO {bytes} {
    if {[binary scan $bytes iu magic] != 1 || $magic != 0xfeedfacf} {return {}}
    binary scan $bytes @16iu ncmds
    set kinds {12 load 13 id 24 load 28 rpath 31 load 35 load}
    set off 32
    set out {}
    for {set i 0} {$i < $ncmds} {incr i} {
        if {[binary scan $bytes @${off}iuiu cmd size] != 2 || $size < 8} break
        set cmd [expr {$cmd & 0x7fffffff}]
        if {[dict exists $kinds $cmd]} {
            binary scan $bytes @[expr {$off + 8}]iu str
            set s [string range $bytes [expr {$off + $str}] [expr {$off + $size - 1}]]
            set z [string first \0 $s]
            if {$z >= 0} {set s [string range $s 0 [expr {$z - 1}]]}
            lappend out [list [dict get $kinds $cmd] $s]
        }
        incr off $size
    }
    return $out
}

# Is PATH of a load command one that each user has?
proc kitpaths::portable {path} {
    foreach p {@loader_path @executable_path @rpath /usr/lib/ /System/} {
        if {[string match $p* $path]} {return 1}
    }
    return 0
}

# Each fault "FILE: KIND PATH" of the .dylib files under DIR.
proc kitpaths::check {dir} {
    set faults {}
    set todo [list $dir]
    while {[llength $todo]} {
        set todo [lassign $todo d]
        foreach f [lsort [glob -nocomplain -directory $d *]] {
            if {[file type $f] eq "directory"} {lappend todo $f; continue}
            if {![string match *.dylib $f] || [file type $f] ne "file"} continue
            set ch [open $f rb]
            set bytes [read $ch]
            close $ch
            foreach kp [machO $bytes] {
                lassign $kp kind path
                if {![portable $path]} {lappend faults "[file tail $f]: $kind $path"}
            }
        }
    }
    return $faults
}
