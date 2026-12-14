# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds and checks the C, Zig, Go, and Rust versions of the examples of
# the widget pages (examples/widgets/, docs/site/fm/ztk.tcl
# z::nativeTabs). Run it from the top of the repo, after `zig build`,
# `zig build libztk`, and `zig build widget-examples`:
#
#   zig-out/bin/ztk --headless --allow file,channels,exec,env tools/widget-langs.tcl ?-strict? ?NAME ...?
#
# For each example NAME of the pages (a line <!-- widget: NAME; ... -->)
# with a program in examples/widgets/, the check:
#
# 1. Needs a program in each of the four languages.
# 2. Builds each one: C with `zig cc` against zig-out/include and the
#    libraries of libztk, Go with `go vet` and `go build`, Rust with
#    `cargo build`. The Zig programs are in ztk-widget-examples.
# 3. Runs each one with the headless backend, and compares its picture
#    with the picture of the Tcl version of the page. A pixel differs when
#    a channel differs by more than 24. The pictures must have the same
#    size, and at most 1% of the pixels may differ, or the share of the
#    example in `loose`.
#
# The C programs need the headers of Tcl 8.6 (tcl.h): TCL_INCLUDE names
# their folder, such as packaging/libztcl/include of ztcl.
#
# The C, Go, and Rust programs run on libztk: ZTK_SCRIPT sources a script
# that writes the picture and exits. The Zig program writes the picture
# with ZTK_SCREENSHOT (src/api/Ui.zig). With no `go` or no `cargo` on the
# PATH, the check skips that language. -strict makes that a failure.
# NAME limits the check to some examples.
#
# The output has one line for each program: NAME LANG ok|FAIL|skip, and
# the reason. The exit code is 1 when a program fails.

package require Tk
wm withdraw .

set strict 0
set only {}
foreach a $argv {
    if {$a eq "-strict"} { set strict 1 } else { lappend only $a }
}
set top [pwd]
set ztk [info nameofexecutable]
set tmp [file join $top zig-out widget-langs]
file delete -force $tmp
file mkdir $tmp
set failed 0

proc say {name lang state {why ""}} {
    puts [string trimright "$name $lang $state $why"]
    if {$state eq "FAIL"} { incr ::failed }
}

proc tool {name} {
    foreach d [split $::env(PATH) :] {
        if {[file executable [file join $d $name]]} { return [file join $d $name] }
    }
    return ""
}

# The examples of the pages: NAME -> the Tcl code of its block.
set code {}
foreach page [glob -nocomplain docs/*.md docs/*/*.md] {
    set f [open $page]
    set lines [split [read $f] \n]
    close $f
    for {set i 0} {$i < [llength $lines]} {incr i} {
        if {![regexp {^<!-- widget: ([a-z0-9-]+);} [lindex $lines $i] -> name]} { continue }
        if {[lindex $lines [incr i]] ne "```tcl"} { error "$page: no tcl block after the widget line of $name" }
        set body {}
        while {[lindex $lines [incr i]] ne "```"} { lappend body [lindex $lines $i] }
        dict set code $name [join $body \n]
    }
}

# The names with a program in one or more languages.
set files {}
foreach {lang pat} {c examples/widgets/c/*.c zig examples/widgets/zig/*.zig
        go examples/widgets/go/*/main.go rust examples/widgets/rust/src/bin/*.rs} {
    foreach f [glob -nocomplain $pat] {
        set name [file rootname [file tail $f]]
        if {$lang eq "go"} { set name [file tail [file dirname $f]] }
        if {$lang eq "zig" && $name eq "main"} { continue }
        dict lappend files $name $lang
    }
}
set names [lsort [dict keys $files]]
if {[llength $only]} { set names [lmap n $names { expr {$n in $only ? $n : [continue]} }] }

set f [open examples/widgets/zig/main.zig]
set mainZig [read $f]
close $f

# Writes the picture of the main window to $env(ZTK_SHOT) and exits: the
# script of ZTK_SCRIPT for libztk, and the end of the Tcl version.
set shotScript {
    update
    set f [open $env(ZTK_SHOT) wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
    exit
}
set f [open [file join $tmp shot.tcl] w]
puts $f $shotScript
close $f

# Runs PROGRAM with the headless backend and the environment of the dict
# ENV. Gives the empty string, or the reason of a failure.
proc runShot {env args} {
    set keep [array get ::env]
    set ::env(ZTK_HEADLESS) 1
    dict for {k v} $env { set ::env($k) $v }
    set rc [catch {exec {*}$args 2>@1} out]
    array unset ::env
    array set ::env $keep
    if {$rc} { return "the run failed: [string range $out 0 400]" }
    return ""
}

# The share of the pixels in percent that may differ in an example whose
# picture depends on the time of the shot. The loop of game-frames moves a
# ball and writes the count in each frame of the display, and a compiled
# program reaches the shot one or two frames after the Tcl version. The
# thumb of the scrollbar eases to its first view over 160 ms, so its
# length depends on the frame of the shot.
set loose {game-frames 3.0 scrollbar 3.0}

# Compares two PNG files. Gives the empty string, or the reason of a
# difference. LIMIT is the share of the pixels in percent that may differ.
proc compare {a b {limit 1.0}} {
    foreach v {ia ib} file [list $a $b] {
        if {![file exists $file]} { return "no picture" }
        set $v [image create photo -file $file]
    }
    set wa [image width $ia]; set ha [image height $ia]
    set wb [image width $ib]; set hb [image height $ib]
    if {$wa != $wb || $ha != $hb} {
        image delete $ia $ib
        return "the size is ${wb}x$hb, the Tcl version ${wa}x$ha"
    }
    set rows [$ia data]
    set others [$ib data]
    set bad 0
    foreach ra $rows rb $others {
        if {$ra eq $rb} { continue }
        foreach pa $ra pb $rb {
            if {$pa eq $pb} { continue }
            scan $pa #%2x%2x%2x r1 g1 b1
            scan $pb #%2x%2x%2x r2 g2 b2
            if {abs($r1 - $r2) > 24 || abs($g1 - $g2) > 24 || abs($b1 - $b2) > 24} { incr bad }
        }
    }
    image delete $ia $ib
    set share [expr {100.0 * $bad / ($wa * $ha)}]
    if {$share > $limit} { return [format "%.2f%% of the pixels differ" $share] }
    return ""
}

set lib [file join $top zig-out lib]
set inc [file join $top zig-out include]
set go [tool go]
set cargo [tool cargo]
set zig [tool zig]
# The headers of Tcl 8.6 for the C programs: TCL_INCLUDE, or the folder
# of the kit of ztcl beside tk.h in zig-out/include.
set tclInc ""
foreach d [list [expr {[info exists env(TCL_INCLUDE)] ? $env(TCL_INCLUDE) : ""}] $inc /usr/include/tcl8.6] {
    if {$d ne "" && [file exists [file join $d tcl.h]]} { set tclInc $d; break }
}
# The libraries and the defines of the level of libztk (ztk.pc): Tcl 9.1
# by default, Tcl 8.6 with -Dtcl-api=8.6 (ztk#2371).
set cLibs {-ltk8.6 -ltcl8.6}
set cDefs {}
catch {
    set f [open [file join $top zig-out lib pkgconfig ztk.pc]]
    foreach line [split [read $f] \n] {
        if {[string match Libs:* $line]} {set cLibs [lsearch -all -inline [lrange $line 1 end] -l*]}
        if {[string match Cflags:* $line]} {set cDefs [lsearch -all -inline [lrange $line 1 end] -D*]}
    }
    close $f
}

# The builds that cover each program of a language at once.
set goErr ""
if {$go ne "" && [llength $names]} {
    # The binding links through pkg-config: the ztk.pc of `zig build libztk`.
    set ::env(PKG_CONFIG_PATH) [file join $lib pkgconfig]
    if {[catch {exec sh -c "cd examples/widgets/go && go vet ./... 2>&1"} out]} { set goErr "go vet: $out" }
}
set rustErr ""
if {$cargo ne "" && [llength $names]} {
    set ::env(ZTK_LIB_DIR) $lib
    set ::env(CARGO_TARGET_DIR) [file join $tmp cargo]
    # The rpath of build.rs of the binding is for its own crate only.
    set ::env(RUSTFLAGS) "-C link-arg=-Wl,-rpath,$lib"
    if {[catch {exec sh -c "cd examples/widgets/rust && cargo build -q --bins 2>&1"} out]} { set rustErr "cargo build: $out" }
}

foreach name $names {
    if {![dict exists $code $name]} {
        say $name - FAIL "no page has the example <!-- widget: $name; -->"
        continue
    }
    set ref [file join $tmp $name-tcl.png]
    set f [open [file join $tmp $name.tcl] w]
    puts $f [dict get $code $name]
    puts $f $shotScript
    close $f
    set why [runShot [list ZTK_SHOT $ref] $ztk --headless --allow file,channels,env [file join $tmp $name.tcl]]
    if {$why ne ""} {
        say $name tcl FAIL $why
        continue
    }
    foreach lang {c zig go rust} {
        if {$lang ni [dict get $files $name]} {
            say $name $lang FAIL "no program in examples/widgets/$lang"
            continue
        }
        set shot [file join $tmp $name-$lang.png]
        set lz [list ZTK_SHOT $shot ZTK_SCRIPT [file join $tmp shot.tcl]]
        switch -- $lang {
            c {
                if {$zig eq ""} { say $name c [expr {$strict ? "FAIL" : "skip"}] "no zig on the PATH"; continue }
                if {$tclInc eq ""} { say $name c [expr {$strict ? "FAIL" : "skip"}] "no tcl.h of Tcl 8.6: set TCL_INCLUDE"; continue }
                set exe [file join $tmp c-$name]
                if {[catch {exec $zig cc -std=c11 -Wall -Werror -I$inc -I$tclInc {*}$cDefs examples/widgets/c/$name.c -L$lib {*}$cLibs -Wl,-rpath,$lib -o $exe 2>@1} out]} {
                    say $name c FAIL "zig cc: [string range $out 0 400]"
                    continue
                }
                set why [runShot $lz $exe]
            }
            zig {
                if {![regexp "\\.\\{ \"$name\", @import\\(\"$name.zig\"\\) \\}" $mainZig]} {
                    say $name zig FAIL "examples/widgets/zig/main.zig does not list $name.zig"
                    continue
                }
                set why [runShot [list ZTK_SCREENSHOT $shot] [file join $top zig-out bin ztk-widget-examples] $name]
            }
            go {
                if {$go eq ""} { say $name go [expr {$strict ? "FAIL" : "skip"}] "no go on the PATH"; continue }
                if {$goErr ne ""} { say $name go FAIL [string range $goErr 0 400]; continue }
                set exe [file join $tmp go-$name]
                if {[catch {exec sh -c "cd examples/widgets/go && go build -o $exe ./$name 2>&1"} out]} {
                    say $name go FAIL "go build: [string range $out 0 400]"
                    continue
                }
                set why [runShot $lz $exe]
            }
            rust {
                if {$cargo eq ""} { say $name rust [expr {$strict ? "FAIL" : "skip"}] "no cargo on the PATH"; continue }
                if {$rustErr ne ""} { say $name rust FAIL [string range $rustErr 0 400]; continue }
                set why [runShot $lz [file join $tmp cargo debug $name]]
            }
        }
        if {$why eq ""} {
            set why [compare $ref $shot [expr {[dict exists $loose $name] ? [dict get $loose $name] : 1.0}]]
        }
        say $name $lang [expr {$why eq "" ? "ok" : "FAIL"}] $why
    }
}
file delete -force [file join $tmp cargo]
exit [expr {$failed > 0}]
