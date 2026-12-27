# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the runtimes of a release before the release: the folder
# RUNTIMES of `tools/release-runtimes.tcl build` gets its assets and a
# manifest signed with a new key of the check (never the key of the
# release), a build of ztk with the public key of the check serves as the
# user, and `ztk runtime install` must install each runtime of RUNTIMES
# from a local server with the same bytes. So the names of the assets,
# the manifest, the signature, and the version are the ones that
# `ztk runtime` asks for, for each target (src/bundle/runtimes.zig).
# The job runtimes-check of release.yml runs it in a dry run.
# Usage: tclsh tools/runtimes-check.tcl RUNTIMES
# It needs zig, python3 (for the local server: python3 -m http.server),
# curl, and cmp.
# Exit status: 0 when each runtime installs, 1 when one does not.

set root [file dirname [file dirname [file normalize [info script]]]]
set self [info nameofexecutable]
if {[llength $argv] != 1} {
    puts stderr "usage: runtimes-check.tcl RUNTIMES"
    exit 1
}
set rt [file normalize [lindex $argv 0]]
cd $root

proc slurp {path} {
    set ch [open $path rb]
    set data [read $ch]
    close $ch
    return $data
}

set version ""
regexp -line {^ *\.version = "(.*)",$} [slurp build.zig.zon] -> version
set tmp [file join /tmp ztk-runtimes-check.[pid].[expr {int(rand() * 1000000)}]]
file mkdir $tmp
set server ""
proc cleanup {} {
    global server tmp
    if {$server ne ""} {catch {exec kill $server}}
    file delete -force $tmp
}
proc fatal {msg} {
    puts $msg
    cleanup
    exit 1
}

# Runs a program with its output on ours. A failure ends the check.
proc must {args} {
    if {[catch {exec {*}$args >@ stdout 2>@ stderr}]} {
        cleanup
        exit 1
    }
}

set keys [exec zig run tools/runtime-sign.zig -- keygen]
regexp -line {^secret key.*: (.*)$} $keys -> secret
regexp -line {^public key.*: (.*)$} $keys -> public
set ::env(ZTK_RUNTIME_SIGNING_KEY) $secret
must $self tools/release-runtimes.tcl pack $version $rt $tmp/dist
unset ::env(ZTK_RUNTIME_SIGNING_KEY)
# The ztk of the user: the headless backend is enough for `ztk runtime`.
must zig build -Dbackends=headless -Dvulkan=false -Druntime-key=$public -p $tmp/ztk
# A free port of the local machine.
set sock [socket -server {} -myaddr 127.0.0.1 0]
set port [lindex [fconfigure $sock -sockname] 2]
close $sock
set server [exec python3 -m http.server $port --bind 127.0.0.1 --directory $tmp/dist > $tmp/http.log 2>@1 &]
set n 0
while {[catch {exec curl -s -o /dev/null http://127.0.0.1:$port/}]} {
    incr n
    if {$n >= 50} {puts "no server"; cleanup; exit 1}
    after 100
}
set user $tmp/user
file mkdir $user
set fail 0
set count 0
foreach d [lsort [glob -nocomplain -types d -directory $rt *]] {
    set t [file tail $d]
    set f ""
    foreach n {ztk.pc libztk.so ztk.exe ztk ztk.img ztk.wasm} {
        if {[file isfile $d/$n]} {set f $n; break}
    }
    if {$f eq ""} {
        puts "FAIL $t: no runtime in $d/"
        set fail 1
        continue
    }
    incr count
    set env(HOME) $user
    set env(XDG_CACHE_HOME) $user/.cache
    set env(LOCALAPPDATA) $user
    set env(ZTK_RUNTIME_URL) http://127.0.0.1:$port
    set rc [catch {exec $tmp/ztk/bin/ztk runtime install $t --yes > $tmp/out 2>@1}]
    if {$rc} {
        puts "FAIL $t: install"
        puts -nonewline [slurp $tmp/out]
        set fail 1
        continue
    }
    # The file of the cache, from the line "TARGET: installed PATH". Not
    # `ztk runtime path`: for the target of this computer it gives the
    # running ztk.
    set got ""
    regexp -line "^[string map {. \\.} $t]: installed (.*)$" [slurp $tmp/out] -> got
    if {[file tail $got] ne $f || [catch {exec cmp -s $got $d/$f}]} {
        puts "FAIL $t: the installed file $got is not $d/$f"
        set fail 1
        continue
    }
    # The web runtime is a folder: ztk.js comes with ztk.wasm.
    if {$f eq "ztk.wasm" && [catch {exec cmp -s [file dirname $got]/ztk.js $d/ztk.js}]} {
        puts "FAIL $t: no ztk.js next to $got"
        set fail 1
        continue
    }
    # The module in parts comes too (ztk#845): split/ztk.wasm and each file
    # of split/parts/. A check of the release fails with no such folder.
    if {$f eq "ztk.wasm"} {
        set split [concat [glob -nocomplain $d/split/ztk.wasm] [glob -nocomplain $d/split/parts/*.wasm]]
        set bad [expr {[llength $split] < 2 ? "no module in parts in $d/split" : ""}]
        foreach file $split {
            set name [string range $file [string length $d/] end]
            if {[catch {exec cmp -s [file dirname $got]/$name $file}]} {set bad "no $name next to $got"}
        }
        if {$bad ne ""} {
            puts "FAIL $t: $bad"
            set fail 1
            continue
        }
    }
    # The kit of libztk is a folder: its header ztk.h comes with ztk.pc.
    if {$f eq "ztk.pc" && [catch {exec cmp -s [file dirname $got]/include/ztk.h $d/include/ztk.h}]} {
        puts "FAIL $t: no include/ztk.h next to $got"
        set fail 1
        continue
    }
    puts "ok $t $f [file size $d/$f] bytes"
}
if {$count == 0} {
    puts "runtimes-check.tcl: no runtime in $rt"
    cleanup
    exit 1
}
if {!$fail} {
    puts "runtimes-check.tcl: $count runtimes of ztk $version install with their names, signature, and SHA-256"
}
cleanup
exit $fail
