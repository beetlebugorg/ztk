# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Builds and runs the C examples of the pages of the Tk C API
# (docs/tkapi/, ztk#2375) against the Tk 8.6 of the system and against
# libztk, and checks that each output equals the output of the page.
#
#   zig build libztk -Dtcl-api=8.6
#   tclsh tools/tkapi-check.tcl ?PAGE ...?
#
# An example is the C block after a line <!-- tkapi example -->, and its
# output is the next text block. The line
# <!-- tkapi example: not-in-libztk --> marks a function that libztk does
# not have yet: the example runs only against Tk. The tag tk9 marks an
# example of functions that only Tk 9 has: it is not built for Tk 8.6.
# A line can have both tags: <!-- tkapi example: not-in-libztk tk9 -->. Each program is built
# with cc and the headers of Tcl and Tk 8.6 (TK_INCLUDE,
# /usr/include/tcl8.6 by default), linked with -ltk8.6 -ltcl8.6, and run
# twice: on Tk in a private Xvfb (xvfb-run -a), and with
# LD_LIBRARY_PATH on the lib folder of libztk (LIBZTK, zig-out/lib by
# default) and ZTK_HEADLESS=1. The exit code is the count of failures.
#
# With TK9, the folder of a built Tk 9 source tree, and TCL9, the folder
# of a built Tcl 9 source tree, each program is also built with their
# headers, linked with their libraries, and run on them and on the
# libraries of libztk of Tcl 9.1 (LIBZTK9). TK9 and TCL9 can also be
# one installed prefix of Tcl and Tk 9, with include and lib folders.

set root [file dirname [file dirname [file normalize [info script]]]]
proc envOr {name default} {
    global env
    expr {[info exists env($name)] ? $env($name) : $default}
}
set inc [envOr TK_INCLUDE /usr/include/tcl8.6]
set lib [envOr LIBZTK [file join $root zig-out lib]]
set tk9 [envOr TK9 ""]
set tcl9 [envOr TCL9 ""]
set lib9 [envOr LIBZTK9 [file join $root zig-out lib]]
set pages $argv
if {![llength $pages]} {set pages [lsort [glob -directory [file join $root docs tkapi] *.md]]}

# The examples of a page: a list of {line tag code output}.
proc examples {path} {
    set f [open $path]
    set lines [split [read $f] \n]
    close $f
    set out {}
    set n [llength $lines]
    for {set i 0} {$i < $n} {incr i} {
        if {![regexp {^<!-- tkapi example(?:: ([a-z0-9 -]+))? -->$} [lindex $lines $i] - tag]} continue
        set at [expr {$i + 1}]
        set blocks {}
        set j [expr {$i + 1}]
        while {[llength $blocks] < 4 && $j < $n} {
            if {[regexp {^```(c|text)$} [lindex $lines $j] - kind]} {
                set body {}
                incr j
                while {$j < $n && [lindex $lines $j] ne "```"} {lappend body [lindex $lines $j]; incr j}
                lappend blocks $kind [join $body \n]
            }
            incr j
        }
        if {[lindex $blocks 0] ne "c" || [lindex $blocks 2] ne "text"} {
            error "$path:$at: a tkapi example needs a c block and then a text block"
        }
        lappend out [list $at $tag [lindex $blocks 1] [lindex $blocks 3]]
        set i $j
    }
    return $out
}

proc run {cmd} {
    if {[catch {exec {*}$cmd 2>@1} out]} {return [list 1 $out]}
    return [list 0 $out]
}

set tmp [file join [file dirname $lib] tkapi-check]
file mkdir $tmp
set fails 0
set count 0
foreach page $pages {
    foreach ex [examples $page] {
        lassign $ex at tag code want
        incr count
        set name [file rootname [file tail $page]]-$at
        set c [file join $tmp $name.c]
        set exe [file join $tmp $name]
        set f [open $c w]; puts $f $code; close $f
        set builds {}
        if {"tk9" ni $tag} {
            set builds [list 8.6 $exe [list -I$inc $c -ltk8.6 -ltcl8.6] $lib]
        }
        if {$tk9 ne "" && $tcl9 ne "" && [file exists $tk9/include/tk.h]} {
            lappend builds 9.1 $exe-9 [list -I$tk9/include -I$tcl9/include $c \
                -L$tk9/lib -L$tcl9/lib -ltcl9tk9.1 -ltcl9.1 \
                -Wl,--enable-new-dtags,-rpath,$tk9/lib:$tcl9/lib] $lib9
        } elseif {$tk9 ne "" && $tcl9 ne ""} {
            lappend builds 9.1 $exe-9 [list -I$tk9/generic -I$tcl9/generic $c \
                -L$tk9/unix -L$tcl9/unix -ltcl9tk9.1 -ltcl9.1 \
                -Wl,--enable-new-dtags,-rpath,$tk9/unix:$tcl9/unix] $lib9
        }
        if {![llength $builds]} {puts "SKIP $page:$at: needs TK9 and TCL9"}
        foreach {ver out flags zlib} $builds {
            if {[catch {exec cc -o $out -DTCL_THREADS=1 {*}$flags 2>@1} msg]} {
                puts "FAIL $page:$at: build for Tk $ver: $msg"
                incr fails
                continue
            }
            set runs [list "Tk $ver" [list xvfb-run -a $out]]
            if {"not-in-libztk" ni $tag} {
                lappend runs "libztk $ver" [list env LD_LIBRARY_PATH=$zlib ZTK_HEADLESS=1 $out]
            }
            foreach {who cmd} $runs {
                lassign [run $cmd] code got
                if {$code || $got ne $want} {
                    puts "FAIL $page:$at on $who\n  got:  $got\n  want: $want"
                    incr fails
                }
            }
        }
    }
}
puts "tkapi-check: $count examples, $fails failures"
exit [expr {min($fails, 255)}]
