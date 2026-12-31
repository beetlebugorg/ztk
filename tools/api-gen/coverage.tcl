#!/usr/bin/env ztcl
# Run: ztcl --allow file,channels --tclsh tools/api-gen/coverage.tcl ?-list? ?-max N? ?ROOT?
#
# Lists each page of the command reference that has no call of the native
# API, so no C, Zig, Go, or Rust tab. The pages are the commands and the
# subcommands of docs/reference/*.tcl, and the pages of docs/commands/.
# The rules of a match are the rules of z::langs and z::langSub of
# docs/site/fm/ztk.tcl:
#
# - A page of a widget command matches its kind of bindings/langs.json.
# - A page of a command matches each call with the command as its first
#   word of `head` (src/api/calls.zig).
# - A page of a subcommand matches a call with the head {CMD SUB}, or
#   {CMD $w SUB}, or {$w SUB} when the name of the call starts with the
#   kind of the widget or `.on` names the command. `configure` and `cget`
#   of a widget match its `set` and `get` of the kind. A native method of
#   the kind (bindings/c/ztk/KIND.h), such as ztk_notebook_add, matches
#   the subcommand of its name: SUB, SUB_X, X_SUB, or SUBed.
# - A call with the head {$1 SUB}, the command of an object such as an
#   image, matches the subcommand SUB of the command that its name starts
#   with: image_put is `image put`.
#
# It prints the count, and with -list each page. It exits with 1 when
# more than N pages have no call (0 with no -max). CI runs it with the
# count of today as N, so the count only falls: lower N with each PR
# that covers a page.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

package require ztcl::json
set list 0
set max 0
while {[string match -* [lindex $argv 0]]} {
    switch -- [lindex $argv 0] {
        -list { set list 1; set argv [lrange $argv 1 end] }
        -max { set max [lindex $argv 1]; set argv [lrange $argv 2 end] }
        default { puts stderr "coverage.tcl: no option [lindex $argv 0]"; exit 2 }
    }
}
set root [expr {[llength $argv] ? [lindex $argv 0] : [file dirname [file dirname [file dirname [file normalize [info script]]]]]}]

proc slurp {f} { set c [open $f]; set t [read $c]; close $c; return $t }

# The kinds of the widgets: COMMAND -> KIND.
set kinds {}
foreach w [dict get [ztcl::json parse [slurp $root/bindings/langs.json]] widgets] {
    dict set kinds [dict get $w command] [dict get $w kind]
}
# The calls: a list of {NAME HEAD ON}. Each call is one line, and its fields
# can stand in any order, such as `.f` or `.old` before `.head`.
set calls {}
foreach line [split [slurp $root/src/api/calls.zig] \n] {
    if {![regexp {Call\(\.\{ \.name = "([a-z0-9_]+)"} $line -> name]} continue
    if {![regexp {\.head = &\.\{ ?([^\}]*)\}} $line -> head]} continue
    set on ""
    regexp {\.on = &\.\{ ?([^\}]*)\}} $line -> on
    lappend calls [list $name [regexp -all -inline {[^", ]+} $head] [regexp -all -inline {[^", ]+} $on]]
}

# The native methods of a kind, from its C header: not create, set, or get_.
proc natives {kind} {
    global root
    if {![file exists $root/bindings/c/ztk/$kind.h]} { return {} }
    set out {}
    foreach {- m} [regexp -all -inline -line "^int ztk_${kind}_(\\w+)\\(" [slurp $root/bindings/c/ztk/$kind.h]] {
        if {$m ni {create set} && ![string match get_* $m]} { lappend out $m }
    }
    return $out
}

# True when the native method M is the subcommand SUB.
proc nativeIs {m sub} {
    expr {$m eq $sub || $m eq "${sub}ed" || [string match ${sub}_* $m] || [string match *_$sub $m]}
}

proc covered {cmd sub} {
    global kinds calls
    if {$sub eq ""} {
        if {[dict exists $kinds $cmd]} { return 1 }
        foreach c $calls { if {[lindex $c 1 0] eq $cmd} { return 1 } }
        return 0
    }
    if {$sub in {configure cget} && [dict exists $kinds $cmd]} { return 1 }
    if {[dict exists $kinds $cmd]} {
        foreach m [natives [dict get $kinds $cmd]] { if {[nativeIs $m $sub]} { return 1 } }
    }
    set pres [list [string map {:: _} $cmd]_]
    if {[dict exists $kinds $cmd]} { lappend pres [dict get $kinds $cmd]_ }
    foreach c $calls {
        lassign $c name head on
        if {[lindex $head 0] eq $cmd && ([lindex $head 1] eq $sub || ([lindex $head 1] eq {$w} && [lindex $head 2] eq $sub))} { return 1 }
        if {[lindex $head 0] in {$w $1} && [lindex $head 1] eq $sub} {
            if {$cmd in $on} { return 1 }
            foreach p $pres { if {[string match $p* $name]} { return 1 } }
        }
    }
    return 0
}

set pages 0
set missing {}
foreach f [lsort [glob $root/docs/reference/*.tcl]] {
    if {[string match _* [file tail $f]]} continue
    set cmd ""
    foreach line [split [slurp $f] \n] {
        if {[regexp {^command (\S+) \{} $line -> cmd]} {
            incr pages
            if {![covered $cmd ""]} { lappend missing "reference $cmd" }
        } elseif {$cmd ne "" && [regexp {^    subcommand (\S+) \{} $line -> sub]} {
            incr pages
            if {![covered $cmd $sub]} { lappend missing "reference $cmd $sub" }
        }
    }
}
foreach f [lsort [glob -nocomplain $root/docs/commands/*.md $root/docs/commands/*/*.md]] {
    if {[file tail $f] eq "README.md"} continue
    set rel [string range [file rootname $f] [string length $root/docs/commands/] end]
    set cmd ztk::[string map {/ ::} $rel]
    # The title of the page names the command, such as `flex`.
    regexp {^# `([^`]+)`} [slurp $f] -> cmd
    incr pages
    if {![covered $cmd ""]} { lappend missing "commands $cmd" }
}
puts "[llength $missing] of $pages pages have no native call"
if {$list} { foreach m $missing { puts $m } }
if {[llength $missing] > $max} {
    puts "more than $max: add a native call for the new page, or see docs/dev/api-style.md"
    exit 1
}
exit 0
