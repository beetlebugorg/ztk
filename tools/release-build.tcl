# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds the release archives of ztk into a folder.
# Use: tclsh tools/release-build.tcl <version> <dist folder> [target ...]
# The version is the tag with no v (0.1.0-alpha). With no target, the
# script builds each target of the release, one after the other. The
# release workflow gives one target to each job.
#
# Each program is built with its symbols. The script writes the symbols
# of each target to a file of their own (NAME.symbols.tar.gz), then
# strips the program of the archive, so the download of a user has no
# symbols and a crash report still decodes: tools/crash-decode.tcl reads
# the symbol file of the release. The strip keeps each byte of the code,
# so the addresses of a report fit the symbol file. A build with
# -Dstrip=true has other code, and its addresses fit no symbol file.
#
# The script needs zig, git, cp, tar, cksum, and zip (for Windows), and
# llvm-nm and llvm-strip (LLVM_NM and LLVM_STRIP name them, or the PATH
# has them, also with a version suffix such as llvm-strip-18). The
# program of Windows has its symbols in ztk.pdb, which the build writes
# next to it, and is not stripped.
# Exit status: 1 on a failed check, 2 on a wrong call.

set root [file dirname [file dirname [file normalize [info script]]]]
set self [info nameofexecutable]
if {[llength $argv] < 2} {
    puts stderr "usage: release-build.tcl <version> <dist> \[target ...\]"
    exit 2
}
lassign $argv version dist
set targets [lrange $argv 2 end]
if {![llength $targets]} {
    set targets {x86_64-linux-musl aarch64-linux-musl x86_64-linux-gnu.2.28 aarch64-linux-gnu.2.28 x86_64-macos aarch64-macos x86_64-windows}
}
cd $root

proc die {msg} {
    puts stderr "error: $msg"
    exit 1
}

# Runs a program with its output on ours.
proc run {args} {
    exec {*}$args >@ stdout 2>@ stderr
}

proc slurp {path} {
    set ch [open $path rb]
    set data [read $ch]
    close $ch
    return $data
}

if {![file isfile build.zig]} {die "the repository has no build.zig"}
if {![string match "*\.version = \"$version\"*" [slurp build.zig.zon]]} {
    die "the version in build.zig.zon is not $version"
}

set work [file join /tmp ztk-release.[pid].[expr {int(rand() * 1000000)}]]
file mkdir $work
proc cleanup {} {
    global work
    file delete -force $work
}
file mkdir $dist
set options [exec zig build -h]

# The build flags for a target, if the build has the options. Each
# program has the full GUI backend of its platform, the default of the
# build: Wayland, X11, the direct backend, and Vulkan on Linux, and
# AppKit and Metal on macOS.
proc flags {t} {
    global options
    if {[string match *linux* $t]} {
        set backends wayland,direct,headless
    } elseif {[string match *macos* $t]} {
        set backends appkit,headless
    } else {
        set backends headless
    }
    set out {}
    if {[string match *-Dbackends* $options]} {lappend out -Dbackends=$backends}
    # With symbols: the script strips the program after it saved them.
    if {[string match *-Dstrip* $options]} {lappend out -Dstrip=false}
    return $out
}

# Finds an LLVM tool: the variable, the name, or the name with a version.
proc tool {name var} {
    global env
    if {[info exists env($var)] && $env($var) ne ""} {return $env($var)}
    set found [auto_execok $name]
    if {$found ne ""} {return [lindex $found 0]}
    set last ""
    foreach pat [list /usr/bin/$name-* /usr/lib/llvm-*/bin/$name \
            /opt/homebrew/opt/llvm*/bin/$name /usr/local/opt/llvm*/bin/$name] {
        foreach f [lsort [glob -nocomplain $pat]] {
            if {[file executable $f]} {set last $f}
        }
    }
    if {$last ne ""} {return $last}
    die "$name is not on this machine. Install LLVM, or name the tool in a variable."
}
set nm [tool llvm-nm LLVM_NM]
set strip [tool llvm-strip LLVM_STRIP]

set zdirs [lsort [glob -nocomplain -types d zig-pkg/ztcl-*]]
set ztclDir [lindex $zdirs 0]
if {$ztclDir eq "" || ![file isfile $ztclDir/LICENSE]} {
    die "the ztcl package has no LICENSE in zig-pkg"
}

# The commit that `ztk version` prints.
if {[catch {exec git rev-parse --short=7 HEAD} commit]} {set commit ""}

# The web build, the same in each archive: web/ next to the program has
# what `ztk bundle --target wasm` and `--target web` need with no
# --runner (ztk#1329): ztk.wasm, ztk.js, webgpu.js, the modules of ztcl,
# and fonts/. The module in parts (ztk#845) is only in the runtime `web`.
run zig build wasm --prefix $work/wasm
set web $work/web
file mkdir $web/fonts
# The modules of ztcl that ztk.js imports (ztk#2465): ztcl.mjs for a
# grant `dom`, ztcl-web.mjs and its table webidl-table.mjs for `web:`.
foreach f {ztk.wasm ztk.js webgpu.js ztcl-thread-worker.mjs ztcl-async.wasm ztcl.mjs ztcl-web.mjs webidl-table.mjs} {file copy -force $work/wasm/web/$f $web/}
foreach f [glob $work/wasm/web/fonts/*] {file copy -force $f $web/fonts/}
# Each module that a script of web/ imports from "./NAME" must be in web/.
foreach js [glob -directory $web *.js *.mjs] {
    set fd [open $js]; set text [read $fd]; close $fd
    foreach {- f} [regexp -all -inline {(?:from |import\(new URL\()["']\./([A-Za-z0-9_.-]+\.m?js)["']} $text] {
        if {![file isfile $web/$f]} {die "web/[file tail $js] imports $f, which is not in web/"}
    }
}

foreach t $targets {
    run zig build -Dtarget=$t -Doptimize=ReleaseFast -Dcommit=$commit --prefix $work/out/$t {*}[flags $t]
    # The glibc targets name the oldest glibc (x86_64-linux-gnu.2.28); the files do not.
    set name ztk-$version-[regsub {\.[0-9.]+$} $t {}]
    set pkg $work/pkg/$name
    file mkdir $pkg/licenses/ztcl
    file copy -force LICENSE README.md $pkg/
    file copy -force $ztclDir/LICENSE $pkg/licenses/ztcl/
    if {[file isdirectory $ztclDir/licenses]} {
        foreach f [glob -nocomplain $ztclDir/licenses/*] {file copy -force $f $pkg/licenses/ztcl/}
    }
    if {[file isdirectory licenses]} {run cp -r licenses/. $pkg/licenses/}
    if {[file isdirectory assets/fonts]} {
        foreach f [exec find assets/fonts -name {LICENSE*}] {file copy -force $f $pkg/licenses/}
    }
    run cp -r $web $pkg/web
    # The symbols of the target: a text file with one line for each
    # symbol (the address, the type, the name, by address), or the .pdb
    # of Windows.
    set sym $work/sym/$name.symbols
    file mkdir $sym
    if {[string match *windows* $t]} {
        # Each DLL that loads at the start is in each Windows.
        run $self tools/pe-imports.tcl $work/out/$t/bin/ztk.exe
        file copy -force $work/out/$t/bin/ztk.exe $pkg/
        if {[file isfile $work/out/$t/bin/ztk.pdb]} {
            file copy -force $work/out/$t/bin/ztk.pdb $sym/
        }
        set abs [file normalize $dist]
        set old [pwd]
        cd $work/pkg
        run zip -qr $abs/$name.zip $name
        cd $old
    } else {
        # Each dynamic library is in ci/bloat.txt.
        run $self tools/bloat.tcl libs $work/out/$t/bin/ztk
        file copy -force $work/out/$t/bin/ztk $pkg/
        set ch [open $sym/ztk.sym wb]
        puts $ch "# ztk $version $t"
        puts -nonewline $ch [exec $nm -n --defined-only $pkg/ztk]
        puts $ch ""
        close $ch
        set before [exec cksum < $pkg/ztk]
        run $strip --strip-all $pkg/ztk
        if {$before eq [exec cksum < $pkg/ztk]} {
            die "llvm-strip did not change the program of $t"
        }
        if {[regexp -all -line { [tT] } [slurp $sym/ztk.sym]] < 1000} {
            die "the program of $t has no symbols to save"
        }
        run tar -C $work/pkg -czf $dist/$name.tar.gz $name
    }
    # The archive is in its budget (ci/bloat.txt).
    run $self tools/bloat.tcl size $version {*}[glob -nocomplain $dist/$name.tar.gz $dist/$name.zip]
    if {[llength [glob -nocomplain -tails -directory $sym *]]} {
        run tar -C $work/sym -czf $dist/$name.symbols.tar.gz $name.symbols
    }
}
cleanup
