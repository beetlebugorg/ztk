# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Checks that the ztcl package of the pin of build.zig.zon has each file
# of ztcl that build.zig reads (ztk#2456). The lander and the gate build
# with the files of a full checkout of ztcl, but a release fetches ztcl
# as a package, which has only the paths of the .paths list of the
# build.zig.zon of ztcl.
#
#   tclsh tools/ztcl-package.tcl [-pkg DIR] [-build FILE]
#
# The paths: each string of a call .path(...) on the ztcl dependency in
# build.zig, that is on a line with b.dependency("ztcl" or on a name
# that a line binds to it. A call .path(NAME) takes each string of the
# line that binds NAME, less those of a std.mem.eql test. Each path must be under an entry of the .paths
# of ztcl, and must exist in the package folder. -pkg gives the folder;
# the default is zig-pkg/HASH of the hash of the pin, after
# `zig build --fetch`. The exit status is 1 when a path fails.

proc readFile {path} {
    set f [open $path r]
    set t [read $f]
    close $f
    return $t
}

proc main {argv} {
    set root [file dirname [file dirname [file normalize [info script]]]]
    set build [file join $root build.zig]
    set pkg ""
    foreach {k v} $argv {
        switch -- $k {
            -pkg {set pkg $v}
            -build {set build $v}
            default {puts stderr "usage: tclsh tools/ztcl-package.tcl ?-pkg DIR? ?-build FILE?"; exit 2}
        }
    }
    if {$pkg eq ""} {
        set zon [readFile [file join $root build.zig.zon]]
        if {![regexp {\.ztcl\s*=\s*\.\{[^\}]*\.hash\s*=\s*"([^"]+)"} $zon -> hash]} {
            puts stderr "ztcl-package: no hash of ztcl in build.zig.zon"
            exit 2
        }
        set pkg [file join $root zig-pkg $hash]
        if {![file isdirectory $pkg]} {
            puts stderr "ztcl-package: no folder $pkg: run zig build --fetch"
            exit 2
        }
    }
    # The .paths of the package.
    set zon [readFile [file join $pkg build.zig.zon]]
    if {![regexp {\.paths\s*=\s*\.\{([^\}]*)\}} $zon -> list]} {
        puts stderr "ztcl-package: no .paths in $pkg/build.zig.zon"
        exit 2
    }
    set allowed [regexp -all -inline {"[^"]*"} $list]
    set allowed [lmap a $allowed {string trim $a \"}]
    # The names that build.zig binds to the ztcl dependency, and the
    # strings of each const.
    set text [readFile $build]
    set names {}
    set consts [dict create]
    foreach line [split $text \n] {
        if {[regexp {const\s+(\w+)\s*=\s*b\.dependency\("ztcl"} $line -> n]} {lappend names $n}
        if {[regexp {const\s+(\w+)\s*=} $line -> n]} {
            # The strings of a test, such as std.mem.eql(u8, x, "8"), are
            # not paths.
            regsub -all {eql\([^)]*\)} $line {} bare
            dict set consts $n [lmap s [regexp -all -inline {"[^"]*"} $bare] {string trim $s \"}]
        }
    }
    set want {}
    foreach line [split $text \n] {
        set onDep [string match {*b.dependency("ztcl"*} $line]
        foreach n $names {
            if {[regexp "\\m$n\\.path\\(" $line]} {set onDep 1}
        }
        if {!$onDep} continue
        foreach {- arg} [regexp -all -inline {\.path\(([^)]*)\)} $line] {
            set arg [string trim $arg]
            if {[string index $arg 0] eq "\""} {
                lappend want [string trim $arg \"]
            } elseif {[dict exists $consts $arg]} {
                lappend want {*}[dict get $consts $arg]
            } else {
                puts stderr "ztcl-package: build.zig reads a path of ztcl that this check cannot read: $arg"
                exit 2
            }
        }
    }
    set bad 0
    foreach p [lsort -unique $want] {
        set listed 0
        foreach a $allowed {
            if {$a eq "" || $p eq $a || [string match "$a/*" $p]} {set listed 1}
        }
        if {!$listed} {
            puts "FAIL $p: not in the .paths of the ztcl package"
            incr bad
        } elseif {![file exists [file join $pkg $p]]} {
            puts "FAIL $p: not in the package folder"
            incr bad
        } else {
            puts "ok   $p"
        }
    }
    if {$bad} {
        puts "ztcl-package: $bad of [llength [lsort -unique $want]] paths are not in the package"
        exit 1
    }
}

main $argv
