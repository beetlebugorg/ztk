# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The check of the window of `ztk code claude` (tests/code-claude.sh).
# It runs the script of the window with /bin/sh in place of Claude Code,
# at the isolation level of the first argument. It types a line into
# the terminal and changes the size of the window. When the program
# ends, it adds events of a transcript with `note` and prints the screen
# of the terminal and the state of the panel. Then it draws frames for
# the screenshot of `--exit-after-frames`.
set argv [list -isolation [lindex $argv 0] -program /bin/sh -- -c \
    {printf 'hi \342\234\223 ok\n'; read l; stty size; printf 'got %s\n' "$l"}]
source [file join [file dirname [info script]] ../../src/library/code_claude.tcl]

proc check {} {
    namespace upvar ::ztk::claude state state status status h h
    foreach e {
        {kind usage model m1 in 1200 out 340 cache_read 52000 cache_write 900}
        {kind prompt text "Fix the parser"}
        {kind todos list {{completed {Read the parser}} {in_progress {Fix the bug}} {pending {Run the tests}}}}
        {kind tool id t1 name Read arg src/parse.zig}
        {kind result id t1 error 0}
        {kind tool id t2 name Edit arg src/parse.zig}
        {kind result id t2 error 0}
        {kind tool id t3 name Bash arg {zig build test}}
        {kind result id t3 error 1}
        {kind tool id t4 name Grep arg parseWord}
        {kind text text "The parser drops the last word. I fix the loop bound."}
    } {set state [::ztcl::code::claude::note $state $e]}
    ::ztk::claude::show
    update
    puts "status: $status"
    puts "isolation: [dict get $h isolation]"
    puts "screen: [string map {\n |} [string trim [.term get 0 3]]]"
    puts "tools: [lmap id [.side.tools children {}] {.side.tools item $id -text}]"
    puts "tasks: [lmap id [.side.tasks children {}] {.side.tasks item $id -text}]"
    puts "files: [lmap id [.side.files children {}] {.side.files item $id -text}]"
    puts "tokens: [.side.tokens cget -text]"
    puts "status bar: [.status cget -text]"
    puts "size: $::ztk::claude::size"
    ::ztk::claude::key \x1d
    puts "panel off: [llength [grid info .side]]"
    ::ztk::claude::key \x1d
    puts "panel on: [dict get [grid info .side] -column]"
    for {set i 0} {$i < 40} {incr i} {
        .status configure -text "[.status cget -text] "
        update
    }
}

# Waits up to 20 seconds for the end of the program. After 1 second it
# makes the window smaller and types a line.
proc wait {n} {
    if {$n == 10} {
        wm geometry . 900x500
        update
        after 300 {.term send "ab\u2713\r"}
    }
    if {$::ztk::claude::status ni {running starting} || $n >= 200} {
        check
        return
    }
    after 100 [list wait [incr n]]
}
wait 0
