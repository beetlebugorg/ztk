# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The path of a user of the kit of libztk (`ztk sdk`, docs/zig-api.md):
# in a new folder outside the repository, with no build of ztk, an
# example of the widget pages in Go, C, and Rust compiles against the
# kit and runs.
#
#   tclsh tests/sdk-user-path.tcl ZTK KIT ?LANG ...?
#
# ZTK is the ztk program, and KIT the folder of the kit of this computer
# (tools/libztk-kit.tcl). LANG is go, c, or rust; with none, each one
# with its tool on the PATH. The test puts KIT in the cache of a new
# HOME as `ztk sdk install` does, and takes the environment from
# `ztk sdk env`. The Go module is bindings/go of this repository through
# a replace (GOFLAGS=-mod=mod, GOPROXY=off), the one difference from a
# real user: the test needs no network.
# Each program runs headless with ZTK_SCRIPT and must write "ok".
# It prints the time of each step. Exit status: 0 when each language
# passes, 1 on a failure.

set root [file dirname [file dirname [file normalize [info script]]]]
if {[llength $argv] < 2} {
    puts stderr "usage: sdk-user-path.tcl ZTK KIT ?LANG ...?"
    exit 2
}
set ztk [file normalize [lindex $argv 0]]
set kit [file normalize [lindex $argv 1]]
set langs [lrange $argv 2 end]

proc tool {name} {
    foreach d [split $::env(PATH) [expr {$::tcl_platform(platform) eq "windows" ? ";" : ":"}]] {
        foreach n [list $name $name.exe] {
            if {[file executable [file join $d $n]]} { return [file join $d $n] }
        }
    }
    return ""
}
if {![llength $langs]} {
    foreach {l t} {go go c cc rust cargo} {
        if {[tool $t] ne ""} { lappend langs $l }
    }
}

set base [expr {[info exists env(TMPDIR)] ? $env(TMPDIR) : "/tmp"}]
set tmp [file join $base ztk-sdk-user.[pid]]
file delete -force $tmp
file mkdir $tmp
set failed 0

# The environment of a new user: a new HOME and cache, and no path of
# this repository.
# rustup keeps its toolchains in the HOME of the real user.
if {![info exists env(RUSTUP_HOME)] && [info exists env(HOME)]} {
    set env(RUSTUP_HOME) [file join $env(HOME) .rustup]
}
set env(CARGO_HOME) [file join $tmp cargo-home]
set env(HOME) [file join $tmp home]
set env(XDG_CACHE_HOME) [file join $tmp home .cache]
set env(LOCALAPPDATA) [file join $tmp home AppData]
foreach v {ZTK_SDK ZTK_LIB_DIR CGO_LDFLAGS CGO_CFLAGS PKG_CONFIG_PATH LD_LIBRARY_PATH DYLD_LIBRARY_PATH GOFLAGS} {
    unset -nocomplain env($v)
}
set env(GOPATH) [file join $tmp gopath]
set env(GOCACHE) [file join $tmp gocache]
set env(GOMODCACHE) [file join $tmp gomod]
set env(CARGO_TARGET_DIR) [file join $tmp cargo]
set env(ZTK_HEADLESS) 1

# Runs a command in folder DIR; gives the seconds, or fails the language.
proc step {lang what dir args} {
    set t0 [clock milliseconds]
    set old [pwd]
    cd $dir
    set rc [catch {exec {*}$args 2>@1} out]
    cd $old
    set s [format %.1f [expr {([clock milliseconds] - $t0) / 1000.0}]]
    if {$rc} {
        puts "FAIL $lang $what ($s s): [string range $out 0 1500]"
        error failed
    }
    puts "  $lang $what: $s s"
    return $out
}

# The kit in the cache, as `ztk sdk install` leaves it.
regexp {^ztk (\S+)} [exec $ztk --version] -> version
set target [lindex [exec $ztk --version] 3]
regexp {^([^-]+-[^-]+)} $target -> target
set cache [expr {$tcl_platform(os) eq "Darwin" ? [file join $env(HOME) Library Caches] : $env(XDG_CACHE_HOME)}]
if {$tcl_platform(platform) eq "windows"} { set cache $env(LOCALAPPDATA) }
set dest [file join $cache ztk runtime $version sdk-$target]
file mkdir [file dirname $dest]
file copy $kit $dest

# The environment of `ztk sdk env`.
foreach line [split [exec $ztk sdk env -shell sh] \n] {
    if {[regexp {^export ([A-Z_]+)='(.*)'$} $line -> k v]} { set env($k) $v }
}
if {[exec $ztk sdk path] ne $dest} {
    puts "FAIL ztk sdk path: [exec $ztk sdk path], not $dest"
    exit 1
}

# The script of each run: one idle time, then "ok" in a file.
set okFile [file join $tmp ok.txt]
set f [open [file join $tmp ok.tcl] w]
puts $f "update\nset f \[open [list $okFile] w\]\nputs \$f ok\nclose \$f\nexit"
close $f
set env(ZTK_SCRIPT) [file join $tmp ok.tcl]

proc runOk {lang exe} {
    file delete -force $::okFile
    step $lang run [file dirname $exe] $exe
    if {![file exists $::okFile]} {
        puts "FAIL $lang run: no ok"
        error failed
    }
}

foreach lang $langs {
    set dir [file join $tmp $lang]
    file mkdir $dir
    puts "$lang:"
    if {[catch {
        switch -- $lang {
            go {
                file copy [file join $root examples widgets go entry main.go] $dir
                step go "go mod init" $dir go mod init example.com/app
                step go "go mod edit" $dir go mod edit -replace github.com/beetlebugorg/ztk/bindings/go=[file join $root bindings go]
                set env(GOFLAGS) "-mod=mod -modcacherw"
                # No network: go get would also ask the proxy for the tags of
                # the repository. tests/go-get-check.tcl checks go get.
                step go "go mod edit" $dir go mod edit -require github.com/beetlebugorg/ztk/bindings/go@v0.0.0
                set env(GOPROXY) off
                step go "go build (new cache)" $dir go build -o app
                unset env(GOFLAGS)
                runOk go [file join $dir app]
            }
            c {
                file copy [file join $root examples widgets c entry.c] $dir
                set flags [step c pkg-config $dir pkg-config --cflags --libs ztk]
                step c cc $dir cc -o app entry.c {*}$flags
                runOk c [file join $dir app]
            }
            rust {
                step rust "cargo init" $dir cargo init -q --name app
                file copy -force [file join $root examples widgets rust src bin entry.rs] [file join $dir src main.rs]
                step rust "cargo add" $dir cargo add -q --offline ztk --path [file join $env(ZTK_SDK) rust]
                step rust "cargo build" $dir cargo build -q --offline
                runOk rust [file join $env(CARGO_TARGET_DIR) debug app]
            }
            default {
                puts "FAIL $lang: no such language"
                error failed
            }
        }
    } msg]} {
        if {$msg ne "failed"} { puts "FAIL $lang: $msg" }
        incr failed
        continue
    }
    puts "ok $lang"
}

file delete -force $tmp
exit [expr {$failed > 0}]
