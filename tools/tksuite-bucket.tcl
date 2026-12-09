# SPDX-License-Identifier: BSD-2-Clause
# Gives each test of the Tk suite that does not pass on ztk a bucket.
#
# Use: tclsh tools/tksuite-bucket.tcl [-o open.tsv] [tests.tsv]
#      tclsh tools/tksuite-bucket.tcl --wish LOGS > tools/tksuite-wish-tests.tsv
#      tclsh tools/tksuite-bucket.tcl --self-test
#
# tests.tsv is the output of `tclsh tools/tksuite.tcl -p`,
# docs/dev/tksuite-tests.tsv by default. The rules are in
# tools/tksuite-buckets.tsv, and the results of real wish 8.6.16 for each
# test are in tools/tksuite-wish-tests.tsv.
#
# The bucket of a test that fails, is skipped, or is blocked is the bucket
# of the first rule that matches it. A rule has a kind (fail, skip,
# blocked, or *), a glob for `file/name`, and a regular expression for the
# detail: the constraint of a skip, the start of the result of a failure,
# or the reason of a blocked file. With no rule, a skip of a test that
# wish skips too, or a failure of a test that wish fails too, is `tcl`; a
# skip is `feature`, and a failure or a blocked test is `bug`.
#
# --wish reads the logs of `tclsh tools/tk-run.tcl SRC WORK LOGS`, the
# output of tcltest with `-verbose pse` for each file, and prints the
# result of each test in wish: file, kind, name, and the constraint of a
# skip.
#
# It prints the count of each bucket, then the count of the open tests of
# each area of tools/tksuite-areas.tsv, most first, as `area<TAB>NAME
# <TAB>count`. With -o it writes one line for each test that does not
# pass: file, kind, name, count, bucket, reason. The first line of the
# file is the names of the columns, and the file has no comment lines, so
# GitHub shows it as a table. docs/dev/tksuite-open.tsv is the output of
# `tclsh tools/tksuite-bucket.tcl -o docs/dev/tksuite-open.tsv` for
# docs/dev/tksuite-tests.tsv. A tests.tsv can start with the line of the
# names of its columns, as `tools/tksuite.tcl -p` writes it.

set ROOT [file dirname [file dirname [file normalize [info script]]]]
set BUCKETS {bug feature message platform internals fonts tcl}

# The lines of a TSV file with no comment, as lists of cells.
proc rows {path} {
    set ch [open $path r]
    fconfigure $ch -encoding utf-8
    set data [read $ch]
    close $ch
    return [parseRows $data]
}

# The rows of the text of a TSV file, with no comment line and no line of
# the names of the columns (a first field `file`).
proc parseRows {data} {
    set out {}
    foreach line [split $data \n] {
        if {$line ne "" && ![string match #* $line] && ![string match "file\t*" $line]} {
            lappend out [split $line \t]
        }
    }
    return $out
}

proc loadRules {path} {
    global BUCKETS
    set rules {}
    foreach cells [rows $path] {
        if {[llength $cells] != 5} {error "$path: a rule has 5 cells: $cells"}
        lassign $cells kind glob detail bucket reason
        if {$bucket ni $BUCKETS} {error "$path: no bucket '$bucket'"}
        lappend rules [list $kind $glob $detail $bucket $reason]
    }
    return $rules
}

# The kind of each test in wish, as a dict of "file name" to kind.
proc loadWish {path} {
    set wish {}
    foreach c [rows $path] {
        dict set wish [list [lindex $c 0] [lindex $c 2]] [lindex $c 1]
    }
    return $wish
}

proc bucketOf {rules wish file kind name detail} {
    foreach rule $rules {
        lassign $rule rkind glob rx bucket reason
        if {$rkind ne "*" && $rkind ne $kind} continue
        if {![string match $glob $file/$name]} continue
        if {[regexp -- $rx $detail]} {return [list $bucket $reason]}
    }
    set w ""
    if {[dict exists $wish [list $file $name]]} {set w [dict get $wish [list $file $name]]}
    if {$kind eq "skip" && $w eq "skip"} {return {tcl {real wish skips it too}}}
    if {$kind eq "fail" && $w eq "fail"} {return {tcl {real wish fails it too}}}
    if {$kind eq "skip"} {return {feature {a constraint that is false in ztk and true in wish}}}
    return {bug {a difference from wish with no rule}}
}

# The open tests: {file kind name count bucket reason}.
proc classify {rules wish tests} {
    set out {}
    foreach cells $tests {
        lassign [concat $cells {{} {} {} {}}] file kind name detail
        if {$kind eq "pass"} continue
        set count 1
        if {$kind eq "blocked"} {
            set count [lindex [split $detail :] 0]
            if {[string first : $detail] >= 0} {
                set detail [string trim [string range $detail [string first : $detail]+1 end]]
            } else {
                set detail ""
            }
        }
        lassign [bucketOf $rules $wish $file $kind $name $detail] bucket reason
        lappend out [list $file $kind $name $count $bucket $reason]
    }
    return $out
}

set LOG_LINE {^(?:\+\+\+\+ (\S+) (PASSED|SKIPPED)(?:: ?(.*))?|==== (\S+) .*FAILED)$}

# The result of each test in the logs of tk-run.tcl: {file kind name detail}.
proc wishTests {logs} {
    global LOG_LINE
    set out {}
    foreach log [lsort [glob -nocomplain -tails -directory $logs *]] {
        if {![string match *.test.log $log]} continue
        set file [string range $log 0 end-4]
        if {[string match ttk_* $file]} {set file ttk/[string range $file 4 end]}
        set ch [open [file join $logs $log] r]
        fconfigure $ch -encoding utf-8
        foreach line [split [read $ch] \n] {
            if {![regexp -- $LOG_LINE $line -> n1 what detail n4]} continue
            if {$n4 ne ""} {
                # tcltest prints the line of a failure before and after
                # its report.
                set row [list $file fail $n4 ""]
                if {[lindex $out end] ne $row} {lappend out $row}
            } elseif {$what eq "PASSED"} {
                lappend out [list $file pass $n1 ""]
            } else {
                lappend out [list $file skip $n1 [string trim $detail]]
            }
        }
        close $ch
    }
    return $out
}

proc check {got want} {
    if {[llength $got] != [llength $want]} {error "self-test: got <$got>, want <$want>"}
    foreach g $got w $want {if {$g ne $w} {error "self-test: got <$g>, want <$w>"}}
}

proc selfTest {} {
    global LOG_LINE
    set rules {
        {skip * ^win$ platform Windows}
        {fail a.test/a-2.* {^code 1/1} message m}
        {blocked b.test/* pipelines feature f}
    }
    set wish {{a.test a-3} skip {a.test a-4} fail}
    set tests {
        {a.test pass a-0 {}}
        {a.test skip a-1 win}
        {a.test fail a-2.1 {code 1/1: x | want: y}}
        {a.test skip a-3 other}
        {a.test fail a-4 {code 0/0,2: 1 | want: 2}}
        {a.test fail a-5 {code 0/0,2: 1 | want: 2}}
        {a.test skip a-6 other}
        {b.test blocked * {3: command pipelines are not available}}
    }
    set got {}
    foreach r [classify $rules $wish $tests] {
        lappend got [list [lindex $r 2] [lindex $r 3] [lindex $r 4]]
    }
    check $got {
        {a-1 1 platform} {a-2.1 1 message} {a-3 1 tcl}
        {a-4 1 tcl} {a-5 1 bug} {a-6 1 feature} {* 3 feature}
    }
    set res {}
    foreach l {"++++ a-1 PASSED" "++++ a-2 SKIPPED: win" "==== a-3 the desc FAILED" "==== Contents of test case:"} {
        lappend res [regexp -- $LOG_LINE $l]
    }
    check $res {1 1 1 0}
    check [parseRows "file\tkind\tname\tdetail\n# x\na.test\tpass\ta-0\t\n\n"] [list [list a.test pass a-0 {}]]
    puts "ok: tksuite-bucket self test"
}

proc usage {} {
    puts stderr "use: tksuite-bucket.tcl \[-o open.tsv\] \[tests.tsv\] | --self-test"
    exit 2
}

set args $argv
if {$args eq "--self-test"} {
    selfTest
    exit 0
}
if {[lindex $args 0] eq "--wish" && [llength $args] == 2} {
    puts "# The result of each test of Tk 8.6.16 in real wish 8.6.16: file, kind,"
    puts "# name, and the constraint of a skip. Made by"
    puts "# `tclsh tools/tksuite-bucket.tcl --wish LOGS` from the logs of"
    puts "# `xvfb-run -a tclsh tools/tk-run.tcl .tk-src/core-8-6-16 WORK LOGS`, on the"
    puts "# wish of tools/tksuite-wish.tsv."
    fconfigure stdout -encoding utf-8
    foreach r [wishTests [lindex $args 1]] {
        puts [join $r \t]
    }
    exit 0
}
set outPath ""
if {[lindex $args 0] eq "-o"} {
    if {[llength $args] < 2} usage
    set outPath [lindex $args 1]
    set args [lrange $args 2 end]
}
if {[llength $args]} {
    set testsPath [lindex $args 0]
} else {
    set testsPath [file join $ROOT docs/dev/tksuite-tests.tsv]
}
set rules [loadRules [file join $ROOT tools/tksuite-buckets.tsv]]
set wish [loadWish [file join $ROOT tools/tksuite-wish-tests.tsv]]
set out [classify $rules $wish [rows $testsPath]]
foreach b $BUCKETS {set totals($b) 0}
set all 0
foreach r $out {
    incr totals([lindex $r 4]) [lindex $r 3]
    incr all [lindex $r 3]
}
foreach b $BUCKETS {puts "$b\t$totals($b)"}
puts "total\t$all"
# The open tests of each area.
foreach r [rows [file join $ROOT tools/tksuite-areas.tsv]] {
    set areaOf([lindex $r 0]) [lindex $r 1]
    set byArea([lindex $r 1]) 0
}
foreach r $out {
    set f [lindex $r 0]
    if {![info exists areaOf($f)]} {error "tools/tksuite-areas.tsv has no area for $f"}
    incr byArea($areaOf($f)) [lindex $r 3]
}
set areas {}
foreach a [array names byArea] {lappend areas [list $a $byArea($a)]}
foreach a [lsort -integer -decreasing -index 1 [lsort -index 0 $areas]] {
    puts "area\t[lindex $a 0]\t[lindex $a 1]"
}
if {$outPath ne ""} {
    set ch [open $outPath w]
    fconfigure $ch -encoding utf-8 -translation lf
    puts $ch [join {file kind name count bucket reason} \t]
    foreach r $out {puts $ch [join $r \t]}
    close $ch
}
