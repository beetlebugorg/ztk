# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The runtimes of a release (src/bundle/runtimes.zig, `ztk runtime`).
#
#   tclsh tools/release-runtimes.tcl build OUT TARGET...
#       builds the runtime of each target into OUT/TARGET/FILE: the
#       targets of Linux, macOS, and Windows with `zig build runtimes`,
#       of iOS too (on macOS, with Xcode), of Android with
#       `zig build android` (with ANDROID_NDK_HOME), and web: the folder
#       of the web build (ztk.wasm, ztk.js, webgpu.js, the modules of
#       ztcl, fonts/).
#   tclsh tools/release-runtimes.tcl pack VERSION RUNTIMES DIST
#       writes DIST/ztk-runtime-VERSION-TARGET.gz for each runtime of
#       RUNTIMES (for web, of OUT/web/web.zip, a zip of the folder; for
#       a kit of libztk, OUT/sdk-TARGET/sdk.zip), and
#       the manifest with tools/runtime-sign.zig. With the secret key of
#       ZTK_RUNTIME_SIGNING_KEY (a dry run, with a key of the check) it
#       signs the manifest too. Without it, the manifest has no signature:
#       the owner signs it (tools/release-sign.tcl).
#
# It needs zig, cp, gzip, and zip. It runs in tclsh 8.5 and later, so the
# job of iOS can use the tclsh of macOS.
# Exit status: 1 on a runtime that is missing, 2 on a wrong call.

set root [file dirname [file dirname [file normalize [info script]]]]
cd $root
set self [info nameofexecutable]

proc usage {} {
    puts stderr "usage: release-runtimes.tcl build OUT TARGET... | pack VERSION RUNTIMES DIST"
    exit 2
}

# Runs a program with its output on ours.
proc run {args} {
    exec {*}$args >@ stdout 2>@ stderr
}

if {![llength $argv]} usage
set cmd [lindex $argv 0]
set argv [lrange $argv 1 end]
switch -- $cmd {
    build {
        if {![llength $argv]} {puts stderr "OUT"; exit 2}
        set out [lindex $argv 0]
        file mkdir $out
        set desk {}
        foreach t [lrange $argv 1 end] {
            if {[string match *-android $t]} {
                run zig build android -Dtarget=$t -Doptimize=ReleaseFast --prefix $out/.android-$t
                file mkdir $out/$t
                file copy -force $out/.android-$t/lib/ztk/runtime/$t/libztk.so $out/$t/
                file delete -force $out/.android-$t
            } else {
                lappend desk $t
            }
        }
        if {[llength $desk]} {
            run zig build runtimes -Druntime-targets=[join $desk ,] --prefix $out/.desk
            run cp -R $out/.desk/lib/ztk/runtime/. $out/
            file delete -force $out/.desk
        }
    }
    pack {
        if {[llength $argv] < 3} usage
        lassign $argv version rt dist
        file mkdir $dist
        set dirs [lsort [glob -nocomplain -types d -directory $rt *]]
        if {![llength $dirs]} {
            puts stderr "release-runtimes.tcl: no runtime in $rt"
            exit 1
        }
        foreach d $dirs {
            set t [file tail $d]
            # The folder of the web build is one zip (src/bundle/runtimes.zig).
            if {[file isfile $d/ztk.wasm]} {
                file delete -force $d/web.zip
                set old [pwd]
                cd $d
                run zip -qr ../.web.zip ztk.wasm ztk.js webgpu.js {*}[lmap f {ztcl-thread-worker.mjs ztcl-async.wasm ztcl.mjs ztcl-web.mjs webidl-table.mjs} {expr {[file isfile $f] ? $f : [continue]}}] {*}[glob -nocomplain split] fonts
                cd $old
                file rename -force $rt/.web.zip $d/web.zip
            }
            # The kit of libztk of `ztk sdk` (tools/libztk-kit.tcl) is one
            # zip of its folder.
            if {[file isfile $d/ztk.pc]} {
                file delete -force $rt/.sdk.zip $d/sdk.zip
                set old [pwd]
                cd $d
                run zip -qr9 ../.sdk.zip {*}[lsort [glob *]]
                cd $old
                file rename -force $rt/.sdk.zip $d/sdk.zip
            }
            # The runtime of the folder: libztk.so, ztk.exe, ztk, ztk.img (the
            # kernel of pi-zero2), or web.zip
            # (a folder of Windows also has ztk.pdb).
            set f ""
            foreach n {sdk.zip libztk.so ztk.exe ztk ztk.img web.zip} {
                if {[file isfile $d/$n]} {set f $n; break}
            }
            if {$f eq ""} {
                puts stderr "release-runtimes.tcl: no runtime in $d/"
                exit 1
            }
            # Each DLL that a runtime of Windows loads at its start is in
            # each Windows (ci/windows-imports.txt).
            if {$f eq "ztk.exe"} {run $self tools/pe-imports.tcl $d/$f}
            # Each dynamic library of a runtime is in ci/bloat.txt, and the
            # file is in its budget.
            if {$f in {ztk libztk.so}} {run $self tools/bloat.tcl libs $d/$f}
            exec gzip -9n -c $d/$f > $dist/ztk-runtime-$version-$t.gz
            run $self tools/bloat.tcl size $version $dist/ztk-runtime-$version-$t.gz
        }
        if {[info exists ::env(ZTK_RUNTIME_SIGNING_KEY)] && $::env(ZTK_RUNTIME_SIGNING_KEY) ne ""} {
            run zig run tools/runtime-sign.zig -- sign $version $rt $dist
        } else {
            run zig run tools/runtime-sign.zig -- manifest $version $rt $dist
        }
    }
    default {
        puts stderr "release-runtimes.tcl: bad command $cmd"
        exit 2
    }
}
