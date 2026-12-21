# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# A table test of the subcommands of the ztk program (ztk#2362): each
# subcommand with each flag of --allow, -- and words after the script, a
# sample of names for doc and help, and paths with a space. Each row
# checks the exit code and one line of the output. Each subcommand of
# `ztk --help` must have rows here, so a new subcommand fails the check.
#
# Run it with the capabilities exec, file, and channels:
#   zig-out/bin/ztk --headless --allow exec,file,channels tests/cli-table.tcl [ztk]

set root [file dirname [file dirname [file normalize [info script]]]]
set ztk [expr {[llength $argv] ? [file normalize [lindex $argv 0]] : "$root/zig-out/bin/ztk"}]
if {![file executable $ztk]} { puts "SKIP: build ztk first: zig build"; exit 77 }
set work [file join [file dirname [file tempfile tmp]] ztk-cli-table-[pid]]
file delete -force $work
file mkdir $work
set fail 0
set rows 0
set covered {}

# run ?-dir DIR? ARGS: the exit code and the output, stdout and stderr.
proc run {args} {
    set dir [pwd]
    if {[lindex $args 0] eq "-dir"} { set dir [lindex $args 1]; set args [lrange $args 2 end] }
    set here [pwd]
    cd $dir
    set code [catch {exec -ignorestderr -- timeout 60 {*}$args 2>@1} out opts]
    cd $here
    if {$code} {
        set ec [dict get $opts -errorcode]
        set code [expr {[lindex $ec 0] eq "CHILDSTATUS" ? [lindex $ec 2] : 1}]
    }
    list $code $out
}

# row NAME CODE LINE PICK RESULT: compares the exit code and one line of
# the output. PICK is first, last, or a pattern: the count of lines that
# match it.
proc row {name want_code want_line pick result} {
    global fail rows
    incr rows
    lassign $result code out
    set lines [split [string trimright $out \n] \n]
    switch -- $pick {
        first { set line [lindex $lines 0] }
        last { set line [lindex $lines end] }
        default { set line [llength [lsearch -all -regexp $lines $pick]] }
    }
    if {$code == $want_code && $line eq $want_line} {
        puts "ok: $name"
    } else {
        puts "FAIL: $name (got $code '$line', want $want_code '$want_line')"
        set fail 1
    }
}

proc write {path text} {
    set f [open $path w]
    puts -nonewline $f $text
    close $f
}

set caps {package interp clock channels file event socket exec random env sqlite thread embedded launch registry keychain defaults notify vm cext credential meter vm_downgrade}
set grants {hotkey webview chromium}

# A script and projects in folders with a space in the name.
set dir [file join $work "a b"]
set proj [file join $dir "proj x"]
file mkdir [file join $proj tests]
write [file join $dir main.tcl] "puts \[list \$argv\]\nexit\n"
write [file join $proj ztcl.project] "format 1\nkind app\nname p\nversion 0.1.0\nmain main.tcl\nallow {$caps}\n"
write [file join $proj main.tcl] "puts \[list \$argv\]\nexit\n"
write [file join $proj tests one.test] "package require tcltest\nnamespace import tcltest::*\ntest one {} {expr 1} 1\ncleanupTests\n"

# A script: the words after it, with --, reach argv as in tclsh.
foreach c [concat $caps $grants] {
    row "script --allow $c -- a b" 0 "{-- a b}" first [run $ztk --headless --allow $c [file join $dir main.tcl] -- a b]
}
row "script with words" 0 "{x {y z}}" first [run $ztk --headless [file join $dir main.tcl] x "y z"]

# run: each row has a project that asks for its capability only, and
# the words after -- go to the project.
lappend covered run
foreach c $caps {
    set one [file join $dir "run $c"]
    file mkdir $one
    write [file join $one ztcl.project] "format 1\nkind app\nname p\nversion 0.1.0\nmain main.tcl\nallow {$c}\n"
    write [file join $one main.tcl] "puts \[list \$argv\]\nexit\n"
    row "run --allow $c -- a b" 0 "{a b}" first [run $ztk run $one --headless --allow $c -- a b]
}
row "run --help" 0 "usage: ztk run \[FOLDER\] \[flags\] \[--\] \[ARG...\]" first [run $ztk run --help]

# test: each capability of the key allow.
lappend covered test
foreach c $caps {
    row "test --allow $c" 0 "tests/one.test:\tTotal\t1\tPassed\t1\tSkipped\t0\tFailed\t0" last [run -dir $proj $ztk test --allow $c]
}

# doc: a Tcl command, a ztk command, a Tk command, and -all.
lappend covered doc
row "doc set" 0 "set VARNAME ?VALUE?" first [run $ztk doc set]
row "doc ztk::flex" 0 "ztk::flex: see https://beetlebug.org/ztk/commands/flex/" first [run $ztk doc ztk::flex]
row "doc button" 0 "button: see https://beetlebug.org/ztk/commands/button/" first [run $ztk doc button]
row "doc -all has lindex" 0 1 {^lindex$} [run $ztk doc -all]

# help: ztk, each subcommand, and an unknown name.
lappend covered help
row "help" 0 "usage: ztk \[flags\] script.tcl \[arguments\]" first [run $ztk help]
foreach s {run test bundle runtime get sdk} {
    row "help $s is its usage" 0 1 "^usage: ztk $s" [run $ztk help $s]
}
row "help nosuch" 2 "ztk help: no command nosuch: run, test, bundle, runtime, get, or sdk" first [run $ztk help nosuch]

# bundle: the check of the web build of a script in a path with a space.
lappend covered bundle
write [file join $dir web.tcl] "set state open\nif {\$state in {open doing}} { label .l -text yes; pack .l }\n"
row "bundle --check of a path with a space" 0 "no findings" last [run -dir $dir $ztk bundle --target web --check web.tcl]

# runtime, get, sdk, image: the usage, with no network and no card.
# direct needs a device.
foreach s {runtime get sdk image} {
    lappend covered $s
    row "$s --help" 0 1 "^usage: ztk $s" [run $ztk $s --help]
}
lappend covered direct
row "direct perf --help" 0 1 "^usage: ztk direct perf" [run $ztk direct perf --help]

# Each subcommand of ztk --help has rows.
lassign [run $ztk --help] code help
foreach s [lsort -unique [regexp -all -inline -line {^\s*(?:usage: )?ztk ([a-z]+)} $help]] {
    if {![regexp {^[a-z]+$} $s] || $s eq "ztk"} continue
    if {$s ni $covered} {
        puts "FAIL: the subcommand $s has no rows in tests/cli-table.tcl"
        set fail 1
    }
}
file delete -force $work
puts "$rows rows"
exit $fail
