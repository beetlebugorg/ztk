# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Runs a command under the memory cap of AGENTS.md (ztk#927): 10G for
# `zig build` and `zig build test`, whose compile of the test binary
# needs about 7.7 GB, and 4G for each other command. (The peak RSS of
# the children of `zig build test -j2` after a change of one source file
# was 7660 MB: ru_maxrss, 2026-12-20, x86_64 Linux, 4 CPUs, 15 GB,
# Zig 0.17.0, Debug.) The kernel ends a
# step at the cap with SIGKILL, and the build runner then prints only
# "failed command" with no test name, so this script prints a line that
# names the cause. With no systemd user session, the command runs with
# no cap. The output and the exit code are those of the command.
# Use: tclsh tools/zig-capped.tcl COMMAND ?ARG ...?
if {![llength $argv]} {
    puts stderr "use: tclsh tools/zig-capped.tcl COMMAND ?ARG ...?"
    exit 2
}
set cap 4G
if {[lrange $argv 0 1] eq {zig build}} {set cap 10G}
set cmd $argv
set limit "a memory limit of this machine"
if {[auto_execok systemd-run] ne "" &&
        ![catch {exec systemd-run --user --scope -q -- true 2>@1}]} {
    set limit "the memory cap (MemoryMax=$cap)"
    set cmd [list systemd-run --user --scope -q -p MemoryMax=$cap -p MemorySwapMax=0 -- {*}$argv]
}
# The output goes on to the terminal line by line, and stays for the check.
set out ""
set f [open |[list {*}$cmd 2>@1] r]
# Tcl 9 stops at a byte that is not UTF-8 without this profile.
catch {fconfigure $f -profile replace}
while {[gets $f line] >= 0} {
    puts $line
    flush stdout
    append out $line \n
}
set status 0
set killed 0
if {[catch {close $f} msg opts]} {
    set code [dict get $opts -errorcode]
    switch [lindex $code 0] {
        CHILDSTATUS {set status [lindex $code 2]}
        CHILDKILLED {set status 137; set killed [expr {[lindex $code 2] eq "SIGKILL"}]}
        default {set status 1}
    }
}
if {$status != 0 && ($killed || $status == 137 || [string match "*terminated with signal KILL*" $out])} {
    puts stderr "killed: likely $limit, not a failed test (ztk#927)"
}
exit $status
