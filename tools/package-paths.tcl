# Builds ztk from a copy that has only the files of .paths of
# build.zig.zon, as a project that fetches ztk as a package gets them. A
# file that build.zig reads and .paths leaves out fails this build.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Usage: tclsh tools/package-paths.tcl

set root [file normalize [file dirname [file dirname [info script]]]]
set f [open $root/build.zig.zon]
set zon [read $f]
close $f
if {![regexp {\.paths\s*=\s*\.\{([^\}]*)\}} $zon -> body]} {
    puts stderr "package-paths: no .paths in build.zig.zon"
    exit 1
}
set tmp [file join [expr {[info exists env(TMPDIR)] ? $env(TMPDIR) : "/tmp"}] ztk-package-[pid]]

# Deletes the folder DIR. Zig fetches packages into zig-pkg of the copy.
# On Windows some of their paths are longer than 260 characters, and some
# are links: Tcl 8.6 leaves such a tree there, at times with no error. rd
# of Windows deletes it.
proc deleteFolder {dir} {
    if {![file exists $dir]} return
    if {$::tcl_platform(platform) eq "windows"} {
        exec cmd /c rd /s /q [file nativename $dir]
    } else {
        file delete -force $dir
    }
}

deleteFolder $tmp
foreach p [regexp -all -inline {"[^"]*"} $body] {
    set p [string trim $p \"]
    file mkdir [file dirname $tmp/$p]
    file copy $root/$p $tmp/$p
}
cd $tmp
set cache [expr {[info exists env(ZIG_CACHE)] ? $env(ZIG_CACHE) : "$root/.zig-cache"}]
set rc [catch {exec zig build --cache-dir $cache << "" 2>@1} out]
cd $root
deleteFolder $tmp
if {$rc} {
    puts "FAIL package-paths: a build with only the files of .paths fails"
    puts $out
    exit 1
}
puts "ok: a build with only the files of .paths passes"
