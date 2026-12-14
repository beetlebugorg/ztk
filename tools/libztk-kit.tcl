# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The kit of libztk for one target: the libraries and the headers that
# a program in C, Go, or Rust links (docs/embedding.md, `ztk sdk`).
#
#   tclsh tools/libztk-kit.tcl VERSION TARGET OUT ?-runtime RT? ?-tcl DIR? ?-tcl-api LEVEL?
#
# It builds `zig build libztk -Doptimize=ReleaseFast -Dstrip=true
# -Dtcl-api=LEVEL` for the Zig target TARGET into
# OUT/libztk-VERSION-NAME/, with NAME the target with no ABI
# (x86_64-linux-gnu.2.28 gives x86_64-linux). LEVEL is 9.1 by default
# (ztk#2368); the kit of another level is OUT/libztk-tclLEVEL-VERSION-NAME/,
# as the kit of 8.6 for an older program. The kit has:
#
#   lib/       libtcl9.1 and libtcl9tk9.1, or the libraries of LEVEL (on
#              Windows: the import libraries; the DLLs are in bin/)
#   include/   ztk.h, ztk/, tcl.h of LEVEL, and tk.h
#   ztk.pc     the file of pkg-config, with the paths of its own folder
#   rust/      the crate of the Rust binding
#   LICENSE, licenses/
#
# The headers of Tcl of the level (tcl.h and the files that it
# includes) come with the build, from the package of ztcl. The license
# of Tcl comes from the commit of ztcl in build.zig.zon, in licenses/ of
# that repository: ztk keeps no copy of it. `-tcl DIR` copies it from a
# checkout of ztcl in place of GitHub.
#
# It writes the folder of the kit as a .tar.gz (a .zip for Windows), the
# asset of the release. With -runtime RT it also copies the kit to
# RT/sdk-NAME/, the runtime of `ztk sdk install` (tools/release-runtimes.tcl
# pack).
# It needs zig, tar, zip, and curl (with no -tcl).

set root [file dirname [file dirname [file normalize [info script]]]]
cd $root

if {[llength $argv] < 3 || [llength $argv] % 2 == 0} {
    puts stderr "usage: libztk-kit.tcl VERSION TARGET OUT ?-runtime RT? ?-tcl DIR? ?-tcl-api LEVEL?"
    exit 2
}
lassign $argv version target out
set rt ""
set tcl ""
set level 9.1
foreach {flag value} [lrange $argv 3 end] {
    switch -- $flag {
        -runtime { set rt $value }
        -tcl { set tcl $value }
        -tcl-api { set level $value }
        default {
            puts stderr "libztk-kit.tcl: bad option $flag"
            exit 2
        }
    }
}
regexp {^([^-]+-[^-]+)} $target -> name
set windows [string match *windows* $target]
if {$level ni {8.6 9.0 9.1}} {
    puts stderr "libztk-kit.tcl: -tcl-api must be 8.6, 9.0, or 9.1"
    exit 2
}
set base [expr {$level eq "9.1" ? "libztk-$version-$name" : "libztk-tcl$level-$version-$name"}]
set kit [file normalize [file join $out $base]]
file delete -force $kit
file mkdir $out

exec zig build libztk -Dtarget=$target -Doptimize=ReleaseFast -Dstrip=true -Dtcl-api=$level --prefix $kit >@ stdout 2>@ stderr
# No library of the kit loads from a folder of the build (ztk#2382).
source [file join [file dirname [info script]] kitpaths.tcl]
set faults [kitpaths::check [file join $kit lib]]
if {[llength $faults]} {
    puts stderr "libztk-kit.tcl: a path of the build in a load command:\n[join $faults \n]"
    exit 1
}
# ztk.pc of the build has the paths of zig-out: the kit has its own.
file delete -force [file join $kit lib pkgconfig]

file copy LICENSE licenses $kit
# The license of Tcl at the commit of ztcl of build.zig.zon.
set tclFiles {licenses/tcl-license.txt}
set f [open build.zig.zon]
set zon [read $f]
close $f
if {![regexp {github.com/beetlebugorg/ztcl#([0-9a-f]{40})} $zon -> commit]} {
    puts stderr "libztk-kit.tcl: build.zig.zon has no commit of ztcl"
    exit 1
}
foreach p $tclFiles {
    set dest [file join $kit licenses [file tail $p]]
    if {$tcl ne ""} {
        file copy -force [file join $tcl $p] $dest
    } else {
        exec curl -fsSL -o $dest https://raw.githubusercontent.com/beetlebugorg/ztcl/$commit/$p
    }
}

# The names of the libraries of the level, as build.zig gives them.
switch $level {
    8.6 { lassign [expr {$windows ? {tcl86t tk86t} : {tcl8.6 tk8.6}}] tclLib tkLib }
    default {
        set n [expr {$windows ? [string map {. {}} $level] : $level}]
        set tclLib tcl$n
        set tkLib tcl9tk$n
    }
}
if {$windows} {
    set libs "-L\${libdir} -l$tkLib -l$tclLib"
} else {
    set libs "-L\${libdir} -Wl,-rpath,\${libdir} -l$tkLib -l$tclLib"
}
# A level of Tcl 9 has the ABI of Tcl 9 in the Go binding (ztk#2368).
set cflags [expr {$level eq "8.6" ? "-I\${includedir}" : "-I\${includedir} -DZTK_TCL9"}]
set f [open [file join $kit ztk.pc] w]
fconfigure $f -translation lf
puts $f "prefix=\${pcfiledir}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: ztk
Description: Tk on ztcl: the C ABI of ztk and the C API of Tcl and Tk $level
Version: $version
URL: https://beetlebug.org/ztk/
Libs: $libs
Cflags: $cflags"
close $f

# The stub of libresolv for a cross build of Go for macOS with zig cc
# (ztk#2376): Go links /usr/lib/libresolv.9.dylib, and Zig has no SDK
# of macOS.
if {[string match *macos* $target]} {
    file mkdir [file join $kit lib stub]
    file copy -force src/bundle/sdk/libresolv.tbd [file join $kit lib stub libresolv.tbd]
    # Go also links -framework CoreFoundation.
    file mkdir [file join $kit lib stub CoreFoundation.framework]
    file copy -force src/bundle/sdk/CoreFoundation.tbd [file join $kit lib stub CoreFoundation.framework CoreFoundation.tbd]
}
file mkdir [file join $kit rust]
file copy bindings/rust/Cargo.toml bindings/rust/build.rs bindings/rust/src [file join $kit rust]

set old [pwd]
cd $out
if {$windows} {
    file delete -force $base.zip
    exec zip -qr9 $base.zip $base
} else {
    exec tar -czf $base.tar.gz $base
}
cd $old
# The runtime of `ztk sdk install` is the kit of the default level.
if {$rt ne "" && $level eq "9.1"} {
    file mkdir $rt
    file delete -force [file join $rt sdk-$name]
    file copy $kit [file join $rt sdk-$name]
}
puts "libztk-kit.tcl: $kit"
