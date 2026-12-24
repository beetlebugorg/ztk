# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Runs the benchmarks whose numbers stand on the public pages of ztk and
# writes one TSV with the release, the commit, and the computer, so the
# pages can be rebuilt from it. It drives the tools that already exist and
# keeps each tool's own output beside the summary.
#
#   zig-out/bin/ztk --headless --allow file,channels,exec,env tools/public.tcl \
#       [--ztk PATH] [--machine TEXT] [--out DIR] [--rounds N] \
#       [--backends LIST] [--only LIST] [--quick]
#
# --ztk      the ztk program to measure. The default is zig-out/bin/ztk.
# --machine  a line that names the computer. The default reads /proc/cpuinfo
#            or sysctl.
# --out      the folder for the results. The default is zig-out/public.
# --rounds   the rounds of the benches that vary, the frame bench and the
#            start. The default is 3. The sizes are the same for each build,
#            so each of those runs once.
# --backends a comma list for the resize bench, from x11, wayland-cpu, and
#            wayland-vulkan. The default is empty: the resize bench needs a
#            Linux host with a private Xvfb or sway, so it is off until a
#            backend is named.
# --only     a comma list of the benches, from bench, resize, wasmsize,
#            size, and start. The default is all but resize.
# --quick    one round with a small input: the frame bench on the touch
#            scene only. It is a smoke test for the script, not a source of
#            numbers.
#
# The frame, resize, and canvas numbers come from `zig build bench`, which
# runs bench/bench.zig. The resize table across backends comes from
# tools/resize-frame.tcl. The wasm sizes come from tools/wasm-size.tcl. The
# program size is the size of the ztk file and its gzip.
#
# The summary is OUT/public.tsv: comment lines of the facts of the run, and
# then one row for each number, with the columns bench, metric, group,
# unit, value, round, ok, and note. A bench that fails writes a row with
# ok 0 and the reason, and the run goes on. The raw output of each tool is
# kept in OUT, so a number this script does not parse is still there.

set root [file dirname [file dirname [file normalize [info script]]]]

# The command that runs a tool of tools/ in a fresh ztk, with the
# capabilities that the tools need.
set ZRUN [list [info nameofexecutable] --headless --allow file,channels,exec,env]

# The whole contents of a file.
proc read_file {path} {
    set f [open $path]
    set t [read $f]
    close $f
    return $t
}

# The median of a list of numbers.
proc median {vals} {
    set v [lsort -real $vals]
    set n [llength $v]
    if {$n == 0} {return ""}
    if {$n % 2} {return [lindex $v [expr {$n / 2}]]}
    return [expr {([lindex $v [expr {$n / 2 - 1}]] + [lindex $v [expr {$n / 2}]]) / 2.0}]
}

# The wall ms of one run of CMD, with its output dropped.
proc wall_ms {cmd} {
    set t [clock microseconds]
    catch {exec {*}$cmd >/dev/null 2>/dev/null}
    return [expr {([clock microseconds] - $t) / 1000.0}]
}

# A line that names the computer.
proc machine {} {
    set os "$::tcl_platform(os) $::tcl_platform(osVersion) $::tcl_platform(machine)"
    set cpu ""
    if {[file readable /proc/cpuinfo]} {
        set text [read_file /proc/cpuinfo]
        foreach key {{model name} Model} {
            if {[regexp -line "^$key\\s*:\\s*(.+)$" $text -> cpu]} break
        }
    } elseif {$::tcl_platform(os) eq "Darwin"} {
        catch {set cpu [exec sysctl -n machdep.cpu.brand_string]}
    }
    return [string trim "$cpu, $os" ", "]
}

# The first line of a message, trimmed.
proc oneline {text} {
    return [string range [string trim [lindex [split $text \n] 0]] 0 200]
}

# One row of the summary.
proc row {bench metric group unit value round ok note} {
    lappend ::ROWS [list $bench $metric $group $unit $value $round $ok $note]
}

# bench: the frame, resize, and canvas cases of bench/bench.zig, through
# `zig build bench`. The output goes to stderr, so it is merged in. The
# frame cases are parsed here, and the whole output is kept as the artifact.
proc do_bench {} {
    set arg {}
    if {$::QUICK} {set arg {-- touch}}
    for {set r 1} {$r <= $::ROUNDS} {incr r} {
        if {[catch {exec zig build bench {*}$arg 2>@1} out]} {
            # A nonzero exit still gives the output in $out when it ran.
            if {![regexp {median} $out]} {
                row bench run all - - $r 0 [oneline $out]
                continue
            }
        }
        set rf [open [file join $::OUT bench-r$r.txt] w]
        puts $rf $out
        close $rf
        row bench artifact all file [file join $::OUT bench-r$r.txt] $r 1 "the full bench output"
        foreach line [split $out \n] {
            if {[regexp {^(\S+)\s+runs\s+\d+\s+median\s+([0-9.]+)\s+us\s+p99\s+([0-9.]+)\s+us} $line -> name med p99]} {
                row bench median_us $name us $med $r 1 ""
                row bench p99_us $name us $p99 $r 1 ""
            }
        }
    }
}

# resize: the per-backend resize table of tools/resize-frame.tcl. It needs a
# Linux host with a private Xvfb or sway, so it runs only for the backends
# that --backends names. The raw output is the artifact.
proc do_resize {} {
    if {![llength $::BACKENDS]} {
        row resize run all - - 1 0 "give --backends x11,wayland-cpu,wayland-vulkan on a Linux host"
        return
    }
    foreach backend $::BACKENDS {
        for {set r 1} {$r <= $::ROUNDS} {incr r} {
            if {[catch {
                exec {*}$::ZRUN [file join $::root tools resize-frame.tcl] $backend $::ZTK 2>@1
            } out]} {
                row resize run $backend - - $r 0 [oneline $out]
                continue
            }
            set path [file join $::OUT resize-$backend-r$r.txt]
            set rf [open $path w]
            puts $rf $out
            close $rf
            row resize artifact $backend file $path $r 1 "the resize-frame output for $backend"
        }
    }
}

# wasmsize: the size of ztk.wasm, from tools/wasm-size.tcl, which needs a
# wasm build. The report prints a table of raw, gzip, brotli, and file.
proc do_wasmsize {} {
    if {[catch {
        exec {*}$::ZRUN [file join $::root tools wasm-size.tcl] report 2>@1
    } out]} {
        row wasmsize run all - - 1 0 [oneline $out]
        return
    }
    set path [file join $::OUT wasm-size.txt]
    set rf [open $path w]
    puts $rf $out
    close $rf
    row wasmsize artifact all file $path 1 1 "the wasm-size report"
    foreach line [split $out \n] {
        if {[regexp {^\s*([0-9]+)\s+(\S+)\s+(\S+)\s+(.+)$} $line -> raw gz br file]} {
            set tail [file tail [string trim $file]]
            row wasmsize raw $tail bytes $raw 1 1 ""
            if {[string is entier -strict $gz]} {row wasmsize gzip $tail bytes $gz 1 1 ""}
        }
    }
}

# size: the size of the ztk program and its gzip. It is the same for each
# build, so it runs once.
proc do_size {} {
    if {![file exists $::ZTK]} {
        row size file program - - 0 0 "no ztk program at $::ZTK"
        return
    }
    row size file program bytes [file size $::ZTK] 0 1 ""
    if {[catch {exec sh -c {gzip -9 -n -c "$1" | wc -c} sh $::ZTK} gz]} {
        row size gzip program - - 0 0 [oneline $gz]
    } else {
        row size gzip program bytes [string trim $gz] 0 1 ""
    }
}

# start: the wall ms of `puts hi` through ztk --headless, the median of a
# batch, once for each round.
proc do_start {} {
    if {![file executable $::ZTK]} {
        row start wall_ms ztk - - 0 0 "no ztk program at $::ZTK"
        return
    }
    set hi [file join $::OUT hi.tcl]
    set f [open $hi w]
    puts $f "puts hi"
    close $f
    set batch [expr {$::QUICK ? 5 : 21}]
    set cmd [list $::ZTK --headless --allow file,channels $hi]
    for {set r 1} {$r <= $::ROUNDS} {incr r} {
        set times {}
        for {set i 0} {$i < $batch} {incr i} {lappend times [wall_ms $cmd]}
        row start wall_ms ztk ms [format %.3f [median $times]] $r 1 "process start, median of $batch"
    }
}

# --- arguments ---
set ZTK [file join $root zig-out bin ztk]
set MACHINE ""
set OUT [file join $root zig-out public]
set ROUNDS 3
set QUICK 0
set BACKENDS {}
set only {bench wasmsize size start}
for {set i 0} {$i < [llength $argv]} {incr i} {
    set a [lindex $argv $i]
    switch -- $a {
        --ztk {set ZTK [lindex $argv [incr i]]}
        --machine {set MACHINE [lindex $argv [incr i]]}
        --out {set OUT [lindex $argv [incr i]]}
        --rounds {set ROUNDS [lindex $argv [incr i]]}
        --backends {set BACKENDS [split [lindex $argv [incr i]] ,]}
        --only {set only [split [lindex $argv [incr i]] ,]}
        --quick {set QUICK 1}
        default {puts stderr "unknown argument: $a"; exit 2}
    }
}
if {$QUICK} {set ROUNDS 1}
if {$MACHINE eq ""} {set MACHINE [machine]}
if {[llength $BACKENDS] && "resize" ni $only} {lappend only resize}
file mkdir $OUT

# The facts of the run. The release is the first line of ztk --version.
set release "unknown"
catch {set release [string trim [lindex [split [exec $ZTK --version] \n] 0]]}
set commit "unknown"
catch {set commit [string trim [exec git -C $root rev-parse HEAD]]}
set load ""
catch {set load [lindex [split [string trim [read_file /proc/loadavg]]] 0]}
set nproc ""
catch {set nproc [string trim [exec nproc]]}

set ::ROWS {}
foreach b $only {
    switch -- $b {
        bench {do_bench}
        resize {do_resize}
        wasmsize {do_wasmsize}
        size {do_size}
        start {do_start}
        default {puts stderr "unknown bench in --only: $b"}
    }
}

# Write the summary.
set out [file join $OUT public.tsv]
set f [open $out w]
puts $f "# repo\tztk"
puts $f "# release\t$release"
puts $f "# commit\t$commit"
puts $f "# computer\t$MACHINE"
puts $f "# date\t[clock format [clock seconds] -format %Y-%m-%dT%H:%M:%SZ -timezone UTC]"
puts $f "# nproc\t$nproc"
puts $f "# load_start\t$load"
puts $f "# quick\t$QUICK"
puts $f "# rounds\t$ROUNDS"
puts $f "# ztk\t$ZTK"
puts $f "bench\tmetric\tgroup\tunit\tvalue\tround\tok\tnote"
foreach r $::ROWS {puts $f [join $r \t]}
close $f
puts "wrote [llength $::ROWS] rows to $out"
