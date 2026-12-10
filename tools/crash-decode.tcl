# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Decodes the ztk frames of a crash report with the symbol file of a release.
#
# Use: tclsh tools/crash-decode.tcl ztk.sym < report.txt
#      tclsh tools/crash-decode.tcl --self-test
#
# The symbol file is ztk.sym of NAME.symbols.tar.gz of the release of the
# program (tools/release-build.tcl): one line for each symbol, with its
# address, its type, and its name, by address. The report is one of:
#
# - A crash report of macOS. A frame line is `N  ztk  0xADDR main + N`,
#   and the line of `ztk` under "Binary Images:" has the load address.
#   The address of a frame in the file is ADDR - LOAD + 0x100000000.
# - The text of the ztk program for a fatal signal (src/sys/crash.zig):
#   `install at 0xADDR, stack: 0xA 0xB ...`. The symbol of `install`
#   gives the difference of the addresses in memory and in the file.
#
# Each ztk frame prints as `ADDR  symbol + offset`. A frame of another
# image prints as it is. The file has only function symbols, so a frame
# has no source line.
# Exit status: 0 when it decodes, 1 on a report or file it cannot use,
# 2 on a wrong call.

set MACHO_BASE 0x100000000

# The sorted {address name} pairs of the text symbols.
proc readSymbols {lines} {
    set syms {}
    foreach line $lines {
        if {[regexp {^([0-9a-fA-F]+) [tT] (\S+)$} [string trim $line] -> a name]} {
            lappend syms [list [scan $a %llx] $name]
        }
    }
    return [lsort -command symCmp $syms]
}

proc symCmp {x y} {
    set c [expr {[lindex $x 0] < [lindex $y 0] ? -1 : [lindex $x 0] > [lindex $y 0]}]
    if {$c != 0} {return $c}
    return [string compare [lindex $x 1] [lindex $y 1]]
}

# `symbol + offset` of an address of the file, or "" when it has none.
proc lookup {syms addr} {
    set lo 0
    set hi [llength $syms]
    while {$lo < $hi} {
        set mid [expr {($lo + $hi) / 2}]
        if {$addr < [lindex $syms $mid 0]} {set hi $mid} else {set lo [expr {$mid + 1}]}
    }
    set i [expr {$lo - 1}]
    if {$i < 0} {return ""}
    lassign [lindex $syms $i] base name
    return "$name + [expr {$addr - $base}]"
}

proc installAddress {syms} {
    foreach s $syms {
        lassign $s addr name
        if {[string match *sys.crash.install $name]} {return $addr}
    }
    return ""
}

# The decoded lines of a report.
proc decode {syms text} {
    global MACHO_BASE
    set out {}
    # The text of the ztk program.
    if {[regexp {install at (0x[0-9a-f]+), stack:((?: 0x[0-9a-f]+)*)} $text -> at words]} {
        set want [installAddress $syms]
        if {$want eq ""} {
            return [list "error: the symbol file has no symbol of sys.crash.install"]
        }
        set slide [expr {$at - $want}]
        foreach word $words {
            set addr [expr {$word - $slide}]
            set name ""
            if {$addr >= [lindex $syms 0 0]} {set name [lookup $syms $addr]}
            if {$name eq ""} {set name "(not in ztk)"}
            lappend out "$word  $name"
        }
        return $out
    }
    # A crash report of macOS.
    set load ""
    set lines [splitLines $text]
    foreach line $lines {
        if {[regexp {^\s*(0x[0-9a-f]+)\s+-\s+0x[0-9a-f]+\s+ztk\y} $line -> a]} {
            set load $a
            break
        }
    }
    if {$load eq ""} {
        return [list "error: the report has no load address of ztk and no text of the ztk program"]
    }
    foreach line $lines {
        if {![regexp {^(\d+)\s+(\S+)\s+(0x[0-9a-f]+)\s+(.*)$} $line -> num image word rest]} {
            if {[string match "Thread *" $line]} {lappend out $line}
            continue
        }
        if {$image eq "ztk"} {
            set name [lookup $syms [expr {$word - $load + $MACHO_BASE}]]
            if {$name eq ""} {set name $rest}
            lappend out [format "%-3s %s  %s" $num $word $name]
        } else {
            lappend out [format "%-3s %s  %s  (%s)" $num $word $rest $image]
        }
    }
    return $out
}

proc splitLines {text} {
    set lines [split [string map [list \r\n \n \r \n] $text] \n]
    if {[lindex $lines end] eq ""} {set lines [lrange $lines 0 end-1]}
    return $lines
}

proc check {got want} {
    if {$got ne $want} {error "self-test: got <$got>, want <$want>"}
}

proc selfTest {} {
    set syms [readSymbols [list \
        "# ztk 9.9.9 aarch64-macos" \
        "0000000100001000 T _main" \
        "0000000100002000 t _bind.runEntry" \
        "0000000100003000 t _sys.crash.install" \
        "0000000100004000 t _vm.Compiler.compileWord" \
        "0000000100005000 D _some_data"]]
    check [llength $syms] 4
    set report "Thread 0 Crashed::  Dispatch queue: com.apple.main-thread
0   ztk                           \t       0x204004010 main + 170284
1   ztk                           \t       0x204002abc main + 165776
2   AppKit                        \t       0x1969834b8 -\[NSWindow x\] + 2820

Binary Images:
       0x204000000 -        0x2049740ef ztk (*) <2ad2916f> /opt/homebrew/*/ztk
"
    set got [decode $syms $report]
    check [string match "Thread 0 Crashed*" [lindex $got 0]] 1
    check [lindex $got 1] "0   0x204004010  _vm.Compiler.compileWord + 16"
    check [lindex $got 2] "1   0x204002abc  _bind.runEntry + 2748"
    check [lindex $got 3] "2   0x1969834b8  -\[NSWindow x\] + 2820  (AppKit)"
    set text "install at 0x304003000, stack: 0x188d48144 0x304002010 0x304004004\nReport it"
    check [decode $syms $text] [list \
        "0x188d48144  (not in ztk)" \
        "0x304002010  _bind.runEntry + 16" \
        "0x304004004  _vm.Compiler.compileWord + 4"]
    check [string match error:* [lindex [decode $syms "no report"] 0]] 1
    puts "ok: crash-decode self-test"
}

if {$argv eq "--self-test"} {
    selfTest
    exit 0
}
if {[llength $argv] != 1} {
    puts stderr "usage: crash-decode.tcl ztk.sym < report.txt"
    exit 2
}
set ch [open [lindex $argv 0] r]
fconfigure $ch -encoding utf-8
set syms [readSymbols [split [read $ch] \n]]
close $ch
if {![llength $syms]} {
    puts stderr "error: [lindex $argv 0] has no symbols"
    exit 1
}
fconfigure stdin -encoding utf-8
fconfigure stdout -encoding utf-8
set lines [decode $syms [read stdin]]
puts [join $lines \n]
exit [expr {[llength $lines] && [string match error:* [lindex $lines 0]]}]
