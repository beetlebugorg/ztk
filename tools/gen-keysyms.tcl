# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Writes src/platform/wl/keysyms.zig from the X11 keysymdef.h, which has
# the license of The Open Group (a permissive license, in the output).
# Use: tclsh tools/gen-keysyms.tcl /usr/include/X11/keysymdef.h > src/platform/wl/keysyms.zig

set ch [open [lindex $argv 0] r]
fconfigure $ch -encoding utf-8
set src [read $ch]
close $ch
set from [string first {Copyright 1987, 1994} $src]
set endMark {from The Open Group.}
set to [expr {[string first $endMark $src] + [string length $endMark] - 1}]
set notice [string range $src $from $to]

set re {(?w)^#define XK_(\w+)\s+0x([0-9a-fA-F]+)\s*(?:/\*\s*(\(?)U\+([0-9A-Fa-f]{4,6}))?}
foreach {all name hex paren cp} [regexp -all -inline -- $re $src] {
    set val [scan $hex %x]
    if {![info exists names($name)]} {set names($name) $val}
    if {$cp ne "" && $paren eq "" && ![info exists uni($val)] && !($val >= 0x20 && $val <= 0xff)} {
        set uni($val) [scan $cp %x]
    }
}

fconfigure stdout -encoding utf-8
puts "//! The names of the X11 key symbols and the Unicode code point of each"
puts "//! symbol that has one. tools/gen-keysyms.tcl made this file from"
puts "//! keysymdef.h of the X11 protocol headers, which has this notice:\n//!"
foreach line [split $notice \n] {
    puts [string trimright "//! $line"]
}
puts "\npub const Name = struct { name: \[\]const u8, sym: u32 };"
puts "pub const Code = struct { sym: u32, cp: u21 };\n"
puts "/// Sorted by name, for a binary search.\npub const names = \[_\]Name{"
foreach n [lsort [array names names]] {
    puts [format {    .{ .name = "%s", .sym = 0x%x },} $n $names($n)]
}
puts "};\n\n/// Sorted by symbol: the symbols outside Latin-1 that have a code point.\npub const codes = \[_\]Code{"
foreach v [lsort -integer [array names uni]] {
    puts [format {    .{ .sym = 0x%x, .cp = 0x%x },} $v $uni($v)]
}
puts "};"
