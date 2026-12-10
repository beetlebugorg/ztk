# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The kit of libztk for one target: the libraries and the headers that
# a program in C, Go, or Rust links (docs/embedding.md, `ztk sdk`).
#
#   tclsh tools/libztk-kit.tcl VERSION TARGET OUT ?-runtime RT? ?-tcl DIR?
#
# It builds `zig build libztk -Doptimize=ReleaseFast -Dstrip=true` for the
# Zig target TARGET into OUT/libztk-VERSION-NAME/, with NAME the target
# with no ABI (x86_64-linux-gnu.2.28 gives x86_64-linux). The kit has:
#
#   lib/       libtcl8.6 and libtk8.6 (on Windows: the import libraries;
#              the DLLs are in bin/)
#   include/   ztk.h, ztk/, tcl.h, and tk.h
#   ztk.pc     the file of pkg-config, with the paths of its own folder
#   rust/      the crate of the Rust binding
#   LICENSE, licenses/
#
# The headers of Tcl (tcl.h and the files that it includes) and the
# license of Tcl come from the commit of ztcl in build.zig.zon, in
# packaging/libztcl/ of that repository: ztk keeps no copy of them.
# `-tcl DIR` takes them from a checkout of ztcl in place of GitHub.
#
# It writes OUT/libztk-VERSION-NAME.tar.gz (a .zip for Windows), the asset
# of the release. With -runtime RT it also copies the kit to RT/sdk-NAME/,
# the runtime of `ztk sdk install` (tools/release-runtimes.tcl pack).
# It needs zig, tar, zip, and curl (with no -tcl).

set root [file dirname [file dirname [file normalize [info script]]]]
cd $root

if {[llength $argv] < 3 || [llength $argv] % 2 == 0} {
    puts stderr "usage: libztk-kit.tcl VERSION TARGET OUT ?-runtime RT? ?-tcl DIR?"
    exit 2
}
lassign $argv version target out
set rt ""
set tcl ""
foreach {flag value} [lrange $argv 3 end] {
    switch -- $flag {
        -runtime { set rt $value }
        -tcl { set tcl $value }
        default {
            puts stderr "libztk-kit.tcl: bad option $flag"
            exit 2
        }
    }
}
regexp {^([^-]+-[^-]+)} $target -> name
set windows [string match *windows* $target]
set kit [file normalize [file join $out libztk-$version-$name]]
file delete -force $kit
file mkdir $out

exec zig build libztk -Dtarget=$target -Doptimize=ReleaseFast -Dstrip=true --prefix $kit >@ stdout 2>@ stderr

file copy LICENSE licenses $kit
# The headers and the license of Tcl at the commit of ztcl of build.zig.zon.
set tclFiles {packaging/libztcl/include/tcl.h packaging/libztcl/include/tclDecls.h
    packaging/libztcl/include/tclPlatDecls.h packaging/libztcl/include/tclTomMath.h
    packaging/libztcl/include/tclTomMathDecls.h licenses/tcl-license.txt}
set f [open build.zig.zon]
set zon [read $f]
close $f
if {![regexp {github.com/beetlebugorg/ztcl#([0-9a-f]{40})} $zon -> commit]} {
    puts stderr "libztk-kit.tcl: build.zig.zon has no commit of ztcl"
    exit 1
}
foreach p $tclFiles {
    set dest [file join $kit [expr {[string match *.h $p] ? "include" : "licenses"}] [file tail $p]]
    if {$tcl ne ""} {
        file copy -force [file join $tcl $p] $dest
    } else {
        exec curl -fsSL -o $dest https://raw.githubusercontent.com/beetlebugorg/ztcl/$commit/$p
    }
}

if {$windows} {
    set libs "-L\${libdir} -ltk86t -ltcl86t"
} else {
    set libs "-L\${libdir} -Wl,-rpath,\${libdir} -ltk8.6 -ltcl8.6"
}
set f [open [file join $kit ztk.pc] w]
fconfigure $f -translation lf
puts $f "prefix=\${pcfiledir}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: ztk
Description: Tk on ztcl: the C ABI of ztk and the C API of Tcl and Tk 8.6
Version: $version
URL: https://beetlebug.org/ztk/
Libs: $libs
Cflags: -I\${includedir}"
close $f

file mkdir [file join $kit rust]
file copy bindings/rust/Cargo.toml bindings/rust/build.rs bindings/rust/src [file join $kit rust]

set old [pwd]
cd $out
if {$windows} {
    file delete -force libztk-$version-$name.zip
    exec zip -qr9 libztk-$version-$name.zip libztk-$version-$name
} else {
    exec tar -czf libztk-$version-$name.tar.gz libztk-$version-$name
}
cd $old
if {$rt ne ""} {
    file mkdir $rt
    file delete -force [file join $rt sdk-$name]
    file copy $kit [file join $rt sdk-$name]
}
puts "libztk-kit.tcl: $kit"
