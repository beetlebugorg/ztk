# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds the wheel of ztk-tkinter (ztk#886, ztk#890): the package of
# packaging/python and the Tcl and Tk libraries of libztk of each level.
#
# Use: ztk --headless tools/libztk/wheel.tcl OUTDIR PREFIX...
#
# Each PREFIX is the -p folder of `zig build libztk -Dtcl-api=LEVEL
# -Doptimize=ReleaseFast`, for one level or more (one folder can have
# them all). The wheel has each level it finds, in
# ztk_tkinter/lib/LEVEL/. The libraries say the platform of the wheel:
# a DLL of x86-64 gives win_amd64, and an ELF library of x86-64 or
# AArch64 gives manylinux_2_28_x86_64 or manylinux_2_28_aarch64. The
# version is the one of build.zig.zon, in the form of PEP 440.
#
# A wheel is a zip with the files of the package and a folder
# NAME-VERSION.dist-info with METADATA, WHEEL, and RECORD (the sha256
# and the size of each file). Each file is deflated and has the time
# 1980-01-01 00:00, so the same inputs give the same wheel.
package require ztcl::crypto

proc fail {text} {
    puts stderr "wheel.tcl: $text"
    exit 1
}

if {[llength $argv] < 2} {
    fail "use: ztk --headless tools/libztk/wheel.tcl OUTDIR PREFIX..."
}
set out [lindex $argv 0]
set prefixes [lrange $argv 1 end]
set root [file normalize [file join [file dirname [info script]] .. ..]]

proc readBin {path} {
    set f [open $path rb]
    set data [read $f]
    close $f
    return $data
}

# The version of build.zig.zon, such as 1.0.0-beta.14, as 1.0.0b14.
set zon [readBin [file join $root build.zig.zon]]
if {![regexp {\.version\s*=\s*"([^"]+)"} $zon -> version]} {
    fail "no .version in build.zig.zon"
}
if {[regexp {^([0-9.]+)-(alpha|beta|rc)\.([0-9]+)$} $version -> base kind n]} {
    set version $base[dict get {alpha a beta b rc rc} $kind]$n
}

# The libraries of each level, with the names that _tkinter links.
set names {
    dll {8.6 {tcl86t.dll tk86t.dll} 9.0 {tcl90.dll tcl9tk90.dll} 9.1 {tcl91.dll tcl9tk91.dll}}
    so {8.6 {libtcl8.6.so libtk8.6.so} 9.0 {libtcl9.0.so libtcl9tk9.0.so} 9.1 {libtcl9.1.so libtcl9tk9.1.so}}
}

# The platform tag of a library, from the machine of its header.
proc platformOf {path} {
    set f [open $path rb]
    set head [read $f 4096]
    close $f
    if {[string range $head 0 1] eq "MZ"} {
        binary scan $head @60i pe
        binary scan $head @[expr {$pe + 4}]su machine
        switch -- $machine {
            34404 { return win_amd64 }
            43620 { return win_arm64 }
        }
    } elseif {[string range $head 0 3] eq "\x7fELF"} {
        binary scan $head @18su machine
        switch -- $machine {
            62 { return manylinux_2_28_x86_64 }
            183 { return manylinux_2_28_aarch64 }
        }
    }
    fail "$path is no library of x86-64 or AArch64 for Windows or Linux"
}

# The files of the wheel: a list of name and data.
set files {}
set platform ""
set levels {}
foreach prefix $prefixes {
    foreach kind {dll so} {
        set dir [file join $prefix [expr {$kind eq "dll" ? "bin" : "lib"}]]
        dict for {level pair} [dict get $names $kind] {
            if {$level in $levels} continue
            set paths {}
            foreach n $pair { lappend paths [file join $dir $n] }
            if {![file isfile [lindex $paths 0]] || ![file isfile [lindex $paths 1]]} continue
            set p [platformOf [lindex $paths 0]]
            if {$platform ne "" && $p ne $platform} {
                fail "the libraries are for $platform and $p"
            }
            set platform $p
            lappend levels $level
            foreach path $paths {
                lappend files ztk_tkinter/lib/$level/[file tail $path] [readBin $path]
            }
        }
    }
}
if {$levels eq ""} {
    fail "no libraries of libztk in $prefixes: zig build libztk -Dtcl-api=LEVEL -p PREFIX"
}
set pkg [file join $root packaging python]
foreach n [lsort [glob -directory [file join $pkg ztk_tkinter] -tails *.py]] {
    lappend files ztk_tkinter/$n [readBin [file join $pkg ztk_tkinter $n]]
}
lappend files ztk_tkinter.pth [readBin [file join $pkg ztk_tkinter.pth]]

set info ztk_tkinter-$version.dist-info
set tag py3-none-$platform
lappend files $info/METADATA [join [list \
    "Metadata-Version: 2.1" \
    "Name: ztk-tkinter" \
    "Version: $version" \
    "Summary: The stock tkinter of Python on ztk" \
    "Home-page: https://github.com/beetlebugorg/ztk" \
    "License: BSD-2-Clause" \
    "Requires-Python: >=3.9" \
    "" \
    "The _tkinter of the Python install loads the Tcl and Tk libraries of libztk, with no change to the install. ZTK_TKINTER=0 gives the stock Tk." \
    ""] \n]
lappend files $info/WHEEL [join [list \
    "Wheel-Version: 1.0" \
    "Generator: ztk tools/libztk/wheel.tcl" \
    "Root-Is-Purelib: false" \
    "Tag: $tag" \
    ""] \n]

# RECORD: the path, sha256= and the hash in base64 of URLs with no
# padding, and the size, of each file. RECORD itself has no hash.
set record ""
foreach {name data} $files {
    set h [string map {+ - / _ = ""} [binary encode base64 [ztcl::crypto hash sha256 $data]]]
    append record "$name,sha256=$h,[string length $data]\n"
}
append record "$info/RECORD,,\n"
lappend files $info/RECORD $record

# The zip, with the time 1980-01-01 00:00 (DOS date 33, time 0).
set zip ""
set central ""
set count 0
foreach {name data} $files {
    set crc [zlib crc32 $data]
    set packed [zlib deflate $data 9]
    set offset [string length $zip]
    append zip [binary format a4sssssiiiss PK\x03\x04 20 0 8 0 33 $crc \
        [string length $packed] [string length $data] [string length $name] 0] $name $packed
    # Made by 3 (Unix) so the mode 0644 in the high half of the
    # external attributes holds.
    append central [binary format a4ssssssiiisssssii PK\x01\x02 [expr {0x0314}] 20 0 8 0 33 $crc \
        [string length $packed] [string length $data] [string length $name] 0 0 0 0 \
        [expr {0o100644 << 16}] $offset] $name
    incr count
}
set cdoffset [string length $zip]
append zip $central [binary format a4ssssiis PK\x05\x06 0 0 $count $count \
    [string length $central] $cdoffset 0]

file mkdir $out
set whl [file join $out ztk_tkinter-$version-$tag.whl]
set f [open $whl wb]
puts -nonewline $f $zip
close $f
puts "$whl: levels $levels, [string length $zip] bytes"
exit
