# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Gives each test of the Tk suite that does not pass on ztk a bucket.
#
# Use: tclsh tools/tksuite-bucket.tcl [-tag TAG] [-o open.tsv] [tests.tsv]
#      tclsh tools/tksuite-bucket.tcl [-tag TAG] --wish LOGS > tools/tksuite-wish-tests.tsv
#      tclsh tools/tksuite-bucket.tcl --pages | --check
#      tclsh tools/tksuite-bucket.tcl [-tag TAG] --compare NEW.tsv [OLD.tsv]
#      tclsh tools/tksuite-bucket.tcl --self-test
#
# tests.tsv is the output of `tclsh tools/tksuite.tcl -p`,
# docs/dev/tksuite-tests.tsv by default. The rules are in
# tools/tksuite-buckets.tsv, and the results of real wish 8.6.16 for each
# test are in tools/tksuite-wish-tests.tsv.
#
# -tag core-9-1-0 selects the suite of Tk 9.1.0: the tests are in
# docs/dev/tksuite9-tests.tsv by default, and the results of real wish
# 9.1.0 for each test are in tools/tksuite-wish91-tests.tsv. The rules are
# the same. The files of Tk 9.1.0 need no area. The default is core-8-6-16.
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
#
# --pages writes the results of docs/dev/tksuite-tests.tsv (Tk 8.6.16) and
# docs/dev/tksuite9-tests.tsv (Tk 9.1.0) into the docs:
# the page docs/compatibility.md, the chart of the home page between the
# lines `<!-- compat-chart:start -->` and `<!-- compat-chart:end -->` (the
# pass rates, under the platforms) and `<!-- compat-bars:start -->` and
# `<!-- compat-bars:end -->` (the chart of all tests) of
# docs/site/index.html, and the line of the pass rate in README.md and
# docs/faq.md (the line that starts with "On the test suite of Tk"). The
# two suites have the same rule for the pass rate: the tests that pass,
# divided by the tests that apply. A test that real wish of the same
# release skips or fails does not apply. The page has a section for Tk
# 9.1.0 with its totals and its files, and the chart has a second row
# with its pass rate. The date and the commit of each run are in the head
# of docs/dev/tksuite-files.tsv and docs/dev/tksuite9-files.tsv, which
# `tools/tksuite.tcl -o` writes. The chart
# has the markup and the classes of the chart of the ztcl site
# (docs/dev/compat-chart.md of ztcl). --check writes no file, prints each
# file that differs from what --pages writes, and each row of
# docs/dev/tksuite-files.tsv whose counts differ from those of its tests in
# docs/dev/tksuite-tests.tsv, and exits with 1 if one does. A blocked file
# has one row for its tests, so its counts are not checked.
#
# --compare reads two outputs of `tools/tksuite.tcl -p`, NEW and OLD
# (the record of the tag by default: docs/dev/tksuite-tests.tsv, or
# docs/dev/tksuite9-tests.tsv with -tag core-9-1-0), prints each test that passes
# in OLD and does not pass in NEW with its result, and the counts, and
# exits with 1 when a test was lost. The scheduled run of CI uses it.

set ROOT [file dirname [file dirname [file normalize [info script]]]]
set BUCKETS {bug feature message platform internals fonts tcl}

# The record of the tests of a tag, relative to the root.
proc recordOf {tag} {
    expr {$tag eq "core-9-1-0" ? "docs/dev/tksuite9-tests.tsv" : "docs/dev/tksuite-tests.tsv"}
}

# The lines of a TSV file with no comment, as lists of cells.
proc rows {path} {
    set ch [open $path r]
    fconfigure $ch -encoding utf-8
    # A failure can print bytes that are not UTF-8. Tcl 9 and ztcl stop
    # at them unless the profile replaces them; Tcl 8.6 has no profile.
    catch {fconfigure $ch -profile replace}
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

# A line for each file of FILES (rows of tksuite-files.tsv: file, total,
# pass, fail, skip, blocked, status) whose counts differ from those of its
# rows in TESTS (rows of tksuite-tests.tsv). A file with blocked tests is
# left out: its one row stands for each of its tests.
proc countDrift {files tests} {
    foreach r $tests {
        lassign $r f kind
        if {![info exists n($f)]} {set n($f) {total 0 pass 0 fail 0 skip 0}}
        dict incr n($f) total
        if {$kind in {pass fail skip}} {dict incr n($f) $kind}
    }
    set out {}
    foreach r $files {
        lassign $r f total pass fail skip blocked
        if {$blocked > 0} continue
        set got [expr {[info exists n($f)] ? $n($f) : {total 0 pass 0 fail 0 skip 0}}]
        set want [list total $total pass $pass fail $fail skip $skip]
        if {$got ne $want} {
            lappend out "$f: tksuite-files.tsv has $total $pass $fail $skip, its tests give [join [dict values $got]]"
        }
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
    set files {
        {a.test 2 1 1 0 0 ok} {b.test 3 0 0 0 3 error} {c.test 1 1 0 0 0 ok}
    }
    set tests {
        {a.test pass a-0 {}} {a.test fail a-1 x} {b.test blocked * y}
        {c.test fail c-0 x}
    }
    check [list [recordOf core-8-6-16] [recordOf core-9-1-0]] {docs/dev/tksuite-tests.tsv docs/dev/tksuite9-tests.tsv}
    check [countDrift $files $tests] [list "c.test: tksuite-files.tsv has 1 1 0 0, its tests give 1 0 1 0"]
    puts "ok: tksuite-bucket self test"
}

proc usage {} {
    puts stderr "use: tksuite-bucket.tcl \[-tag TAG\] \[-o open.tsv\] \[tests.tsv\] | --pages | --check | --compare NEW \[OLD\] | --self-test"
    exit 2
}

# 1234567 as 1,234,567.
proc num {n} {
    set s ""
    while {$n >= 1000} {
        set s ,[format %03d [expr {$n % 1000}]]$s
        set n [expr {$n / 1000}]
    }
    return $n$s
}

proc pct {a b} {
    if {$b == 0} {return -}
    return "[format %.1f [expr {100.0 * $a / $b}]] %"
}

# The results of the chart, in the order of the bar: key, label, group,
# and the meaning on the page.
set RESULTS {
    {pass Pass pass {The test passes.}}
    {bug Bug open {A bug in ztk.}}
    {feature {Missing feature} open {ztk does not have the command, the option, or the behavior yet. A test that did not run because its file stopped early counts here too.}}
    {message {Message differs} open {The error message or the `-errorcode` differs from wish.}}
    {internals {Tk internals} na {The test needs a C test command of the Tk test binary.}}
    {platform {Other platform} na {The test is for Windows or macOS (Aqua), or needs a property of a real X11 display.}}
    {fonts {Exact fonts} na {The test needs the exact X fonts or the metrics of one font. ztk has its own fonts.}}
    {tcl {Skipped by wish too} na {wish 8.6.16 skips or fails the test too.}}
}

# The counts of a run: a dict with all, apply, na, pass, open, the count
# of each result (key total), and the counts of each file (key files: file
# -> result -> count).
proc tally {tests out} {
    global RESULTS
    set zero {}
    foreach r $RESULTS {dict set zero [lindex $r 0] 0}
    set total $zero
    set files {}
    foreach c $tests {
        if {[lindex $c 1] ne "pass"} continue
        set f [lindex $c 0]
        if {![dict exists $files $f]} {dict set files $f $zero}
        dict incr total pass
        dict set files $f pass [expr {[dict get $files $f pass] + 1}]
    }
    foreach r $out {
        lassign $r f kind name n bucket
        if {![dict exists $files $f]} {dict set files $f $zero}
        dict incr total $bucket $n
        dict set files $f $bucket [expr {[dict get $files $f $bucket] + $n}]
    }
    set all 0; set apply 0; set na 0
    foreach r $RESULTS {
        lassign $r key label group
        incr all [dict get $total $key]
        if {$group eq "na"} {incr na [dict get $total $key]} else {incr apply [dict get $total $key]}
    }
    set pass [dict get $total pass]
    dict create all $all apply $apply na $na pass $pass open [expr {$apply - $pass}] total $total files $files
}

# The date and the commit of a run, from the head of its file of the
# counts of each file.
proc runOf {p} {
    set head ""
    foreach line [split [readFile $p] \n] {
        if {[string match #* $line]} {append head " " [string trimleft $line "# "]}
    }
    if {![regexp {on\s+(\d{4}-\d\d-\d\d)\s+at\s+commit\s+(\w+)} $head -> date commit]} {
        error "$p has no date and commit in its head"
    }
    list $date $commit
}

# The row of the chart with the pass rate of a suite.
proc rateRow {suite s} {
    set rate [pct [dict get $s pass] [dict get $s apply]]
    set h "<tr><td class=\"val\"><b>$rate</b><span class=\"meter\"><i style=\"width:[string map {" %" %} $rate]\"></i></span></td>"
    append h "<td class=\"what\">Pass rate of the [num [dict get $s apply]] tests of the $suite suite that apply<small>[num [dict get $s pass]] of all [num [dict get $s all]] tests pass. [num [dict get $s na]] tests do not apply.</small></td></tr>\n"
}

# The section of the page for the suite of Tk 9.1.0.
proc section9 {s date commit} {
    global RESULTS
    set m "## Tk 9.1.0\n\n"
    append m "ztk runs the test suite of Tk 9.1.0 in Tcl 9.1 mode: [dict size [dict get $s files]] files with [num [dict get $s all]] tests, on the headless backend. The run is from $date, at commit `$commit`. The results and the rule of the pass rate are the same as for Tk 8.6.16, but the result Skipped by wish too compares with real wish 9.1.0 (`tools/tksuite-wish91-tests.tsv`). [num [dict get $s na]] of the tests do not apply to ztk. Of the [num [dict get $s apply]] tests that apply, [num [dict get $s pass]] pass ([pct [dict get $s pass] [dict get $s apply]]) and [num [dict get $s open]] are open.\n\n"
    append m "| Tests | Count | Share of all tests |\n|---|--:|--:|\n"
    set all [dict get $s all]
    foreach {t k} {"All tests" all "Tests that apply" apply Pass pass Open open "Do not apply" na} {
        append m "| $t | [num [dict get $s $k]] | [pct [dict get $s $k] $all] |\n"
    }
    append m "\n| Result | Tests |\n|---|--:|\n"
    foreach r $RESULTS {
        lassign $r key name
        append m "| $name | [num [dict get $s total $key]] |\n"
    }
    append m "\nThe table has the files of Tk 9.1.0 with an open test, with the lowest pass rate first.\n\n"
    append m "| File | Apply | Pass | Bug | Missing feature | Message differs | Pass % |\n|---|--:|--:|--:|--:|--:|--:|\n"
    set rowsF {}
    dict for {f c} [dict get $s files] {
        set ap 0
        foreach k {pass bug feature message} {incr ap [dict get $c $k]}
        lappend rowsF [list $f - $ap [dict get $c pass] [dict get $c bug] [dict get $c feature] [dict get $c message]]
    }
    foreach r [lsort -command byOpen $rowsF] {
        lassign $r f a ap ps bg ft ms
        if {$ap == $ps} continue
        append m "| `$f` | [num $ap] | [num $ps] | [num $bg] | [num $ft] | [num $ms] | [pct $ps $ap] |\n"
    }
    append m "\n"
}

# The text of each file that --pages writes, as a dict of path to text.
# t9 is empty, or the tests and the open tests of the run of Tk 9.1.0.
proc pages {tests out {t9 {}}} {
    global ROOT RESULTS
    # The counts of each result, of each file, and of each area.
    foreach r $RESULTS {set total([lindex $r 0]) 0}
    set files {}
    foreach c $tests {
        if {[lindex $c 1] ne "pass"} continue
        set f [lindex $c 0]
        incr total(pass)
        dict incr files $f
        incr byFile($f,pass)
    }
    foreach r $out {
        lassign $r f kind name n bucket
        incr total($bucket) $n
        if {![dict exists $files $f]} {dict set files $f 0}
        incr byFile($f,$bucket) $n
    }
    set all 0; set apply 0; set na 0
    foreach r $RESULTS {
        lassign $r key label group
        incr all $total($key)
        if {$group eq "na"} {incr na $total($key)} else {incr apply $total($key)}
    }
    set pass $total(pass)
    set open [expr {$apply - $pass}]
    set areaFiles {}
    foreach c [rows [file join $ROOT tools/tksuite-areas.tsv]] {
        dict lappend areaFiles [lindex $c 1] [lindex $c 0]
    }
    # file or area -> {apply pass bug feature message}
    proc stats {fs} {
        upvar byFile byFile
        set s {0 0 0 0 0}
        foreach f $fs {
            foreach key {pass bug feature message} i {1 2 3 4} {
                if {[info exists byFile($f,$key)]} {
                    lset s $i [expr {[lindex $s $i] + $byFile($f,$key)}]
                    lset s 0 [expr {[lindex $s 0] + $byFile($f,$key)}]
                }
            }
        }
        return $s
    }
    set areas {}
    dict for {a fs} $areaFiles {
        lappend areas [list $a [llength $fs] {*}[stats $fs]]
    }
    # The lowest pass rate first, so the worst file is at the top; then
    # the most open tests, then the name. A row with no test that applies
    # goes last.
    proc byOpen {a b} {
        lassign [lrange $a 2 3] apa psa
        lassign [lrange $b 2 3] apb psb
        if {($apa == 0) != ($apb == 0)} {return [expr {$apa == 0 ? 1 : -1}]}
        if {$apa > 0} {
            set d [expr {double($psa) / $apa - double($psb) / $apb}]
            if {$d != 0} {return [expr {$d < 0 ? -1 : 1}]}
        }
        set oa [expr {$apa - $psa}]
        set ob [expr {$apb - $psb}]
        if {$oa != $ob} {return [expr {$ob - $oa}]}
        return [string compare [lindex $a 0] [lindex $b 0]]
    }
    set areas [lsort -command byOpen $areas]
    # The date and the commit of the run, from the head of the files.
    set head ""
    set ch [open [file join $ROOT docs/dev/tksuite-files.tsv]]
    foreach line [split [read $ch] \n] {
        if {[string match #* $line]} {append head " " [string trimleft $line "# "]}
    }
    close $ch
    if {![regexp {on\s+(\d{4}-\d\d-\d\d)\s+at\s+commit\s+(\w+)} $head -> date commit]} {
        error "docs/dev/tksuite-files.tsv has no date and commit in its head"
    }
    set rate [pct $pass $apply]
    set s9 {}
    if {[llength $t9]} {
        set s9 [tally {*}$t9]
        lassign [runOf docs/dev/tksuite9-files.tsv] date9 commit9
    }

    # The chart of the home page.
    set h [rateRow "Tk 8.6.16" [dict create all $all apply $apply na $na pass $pass]]
    if {[llength $s9]} {append h [rateRow "Tk 9.1.0" $s9]}
    # The chart of all tests goes in its own block, apart from the rates.
    set hr $h
    set h ""
    append h "<tr><td colspan=\"2\" class=\"cchart-cell\"><div class=\"cchart\">\n"
    append h "<p class=\"cchart-cap\">All [num $all] tests of the Tk 8.6.16 suite</p>\n"
    set label {}
    set bar ""
    foreach r $RESULTS {
        lassign $r key name group
        lappend label "$name: [num $total($key)]"
        append bar "<i class=\"cc-$key\" data-group=\"$group\" style=\"flex-grow:$total($key)\"></i>"
    }
    append h "<div class=\"cchart-bar\" role=\"img\" aria-label=\"All [num $all] tests. [join $label {; }].\">$bar</div>\n"
    append h "<div class=\"cchart-keys\">\n"
    foreach {g title n} [list apply Apply $apply na {Do not apply} $na] {
        append h "<div class=\"cchart-legend\" data-group=\"$g\"><p>$title <b>[num $n]</b></p><ul>"
        foreach r $RESULTS {
            lassign $r key name group
            if {($g eq "na") != ($group eq "na")} continue
            append h "<li><i class=\"cc-$key\" data-group=\"$group\"></i>$name <b>[num $total($key)]</b></li>"
        }
        append h "</ul></div>\n"
    }
    append h "</div>\n"
    append h "<p class=\"cchart-sub\">Where the open tests are</p><ol class=\"cchart-areas\">"
    foreach a [lrange $areas 0 4] {
        set o [expr {[lindex $a 2] - [lindex $a 3]}]
        if {$o > 0} {append h "<li><span>[lindex $a 0]</span> <b>[num $o]</b></li>"}
    }
    append h "</ol>\n"
    append h "<p class=\"cchart-more\"><a href=\"compatibility/\">Where the bugs are</a>: each area and each file</p>\n"
    append h "</div></td></tr>\n"

    # The page.
    set m "# Compatibility\n\n"
    append m "ztk runs the test suite of Tk 8.6.16: [dict size $files] files with [num $all] tests, on the headless backend with the classic theme. The run is from $date, at commit `$commit`. [num $na] of the tests do not apply to ztk. Of the [num $apply] tests that apply, [num $pass] pass ($rate) and [num $open] are open.\n\n"
    if {[llength $s9]} {
        append m "ztk runs the test suite of Tk 9.1.0 too: [dict size [dict get $s9 files]] files with [num [dict get $s9 all]] tests. Of the [num [dict get $s9 apply]] tests that apply, [num [dict get $s9 pass]] pass ([pct [dict get $s9 pass] [dict get $s9 apply]]). \[Tk 9.1.0\](#tk-910) has its totals and its files.\n\n"
        append m "| Suite | Tests | Apply | Pass | Pass rate |\n|---|--:|--:|--:|--:|\n"
        append m "| Tk 8.6.16 | [num $all] | [num $apply] | [num $pass] | $rate |\n"
        append m "| Tk 9.1.0 | [num [dict get $s9 all]] | [num [dict get $s9 apply]] | [num [dict get $s9 pass]] | [pct [dict get $s9 pass] [dict get $s9 apply]] |\n\n"
        append m "The pass rate is the count of the tests that pass, divided by the count of the tests that apply. A test that real wish of the same release skips or fails does not apply.\n\n"
    }
    append m "A test is open when it applies and does not pass. Each open test is a bug, a missing feature, or a message that differs. \[Differences from Tk\](differences.md) gives the differences that a script can see, and the \[Tcl compatibility of ztcl\](https://beetlebug.org/ztcl/compatibility/) gives the results of the language. `tools/tksuite.tcl` runs the suite, `tools/tksuite-bucket.tcl` gives each test that does not pass its result with the rules of `tools/tksuite-buckets.tsv`, and `tclsh tools/tksuite-bucket.tcl --pages` writes this page and the chart of the home page.\n\n"
    append m "## Totals\n\n| Tests | Count | Share of all tests |\n|---|--:|--:|\n"
    foreach {t n} [list "All tests" $all "Tests that apply" $apply Pass $pass Open $open "Do not apply" $na] {
        append m "| $t | [num $n] | [pct $n $all] |\n"
    }
    append m "\n## What each result means\n\n| Result | Applies | Meaning | Tests |\n|---|---|---|--:|\n"
    foreach r $RESULTS {
        lassign $r key name group meaning
        append m "| $name | [expr {$group eq "na" ? "No" : "Yes"}] | $meaning | [num $total($key)] |\n"
    }
    set cols "| Apply | Pass | Bug | Missing feature | Message differs | Pass % |"
    append m "\n## Open tests by area\n\nEach test file has one area in `tools/tksuite-areas.tsv`. The table has the areas with the lowest pass rate first.\n\n"
    append m "| Area | Files $cols\n|---|--:|--:|--:|--:|--:|--:|--:|\n"
    foreach a $areas {
        lassign $a name nf ap ps bg ft ms
        append m "| $name | $nf | [num $ap] | [num $ps] | [num $bg] | [num $ft] | [num $ms] | [pct $ps $ap] |\n"
    }
    append m "\n## Open tests by file\n\nThe table has the files with the lowest pass rate first, so the worst file is at the top. A file with no test that applies has a dash in the column Pass % and comes last.\n\n"
    append m "| File | Area $cols\n|---|---|--:|--:|--:|--:|--:|--:|\n"
    set areaOf {}
    dict for {a fs} $areaFiles {foreach f $fs {dict set areaOf $f $a}}
    set rowsF {}
    foreach f [dict keys $files] {
        set s [stats [list $f]]
        lappend rowsF [list $f [dict get $areaOf $f] {*}$s]
    }
    foreach r [lsort -command byOpen $rowsF] {
        lassign $r f a ap ps bg ft ms
        append m "| `$f` | $a | [num $ap] | [num $ps] | [num $bg] | [num $ft] | [num $ms] | [pct $ps $ap] |\n"
    }

    append m "\n"
    if {[llength $s9]} {append m [section9 $s9 $date9 $commit9]}
    append m "## Run the suite again\n\nThe repository has no copy of the Tk tests. `tools/fetch-tk.tcl` downloads the tags `core-8-6-16` and `core-9-1-0`. The nightly record, `tclsh tools/tksuite-record.tcl`, runs the commands below, and a test that passes stays a pass. `tools/tksuite.tcl -o` writes the date and the commit of the run in the head of `docs/dev/tksuite-files.tsv` and `docs/dev/tksuite9-files.tsv`, and this page reads them there.\n\n"
    append m "```sh\ntclsh tools/tksuite.tcl -j 8 -o docs/dev/tksuite-files.tsv -p docs/dev/tksuite-tests.tsv\ntclsh tools/tksuite.tcl -tag core-9-1-0 -j 8 -o docs/dev/tksuite9-files.tsv -p docs/dev/tksuite9-tests.tsv\ntclsh tools/tksuite-bucket.tcl -o docs/dev/tksuite-open.tsv\ntclsh tools/tksuite-bucket.tcl -tag core-9-1-0 -o docs/dev/tksuite9-open.tsv\ntclsh tools/tksuite-bucket.tcl --pages\n```\n\n"
    append m "`docs/dev/tksuite-tests.tsv` and `docs/dev/tksuite9-tests.tsv` have each test with its result, and `docs/dev/tksuite-open.tsv` and `docs/dev/tksuite9-open.tsv` give each open test its bucket and a reason.\n"

    # The line of the pass rate.
    set line "On the test suite of Tk 8.6.16, [num $pass] of the [num $apply] tests that apply pass ($rate), on the run of $date."
    if {[llength $s9]} {
        set line "On the test suite of Tk 8.6.16, [num $pass] of the [num $apply] tests that apply pass ($rate). On the test suite of Tk 9.1.0, [num [dict get $s9 pass]] of the [num [dict get $s9 apply]] tests that apply pass ([pct [dict get $s9 pass] [dict get $s9 apply]]). The runs are from $date and $date9."
        if {$date eq $date9} {set line "[string range $line 0 end-[string length " The runs are from $date and $date9."]] The runs are from $date."}
    }

    set result [dict create docs/compatibility.md $m]
    set p docs/site/index.html
    set text [readFile $p]
    set re {(<!-- compat-chart:start -->\n).*?(<!-- compat-chart:end -->)}
    if {![regsub $re $text "\\1[string map {\\ \\\\ & \\&} $hr]\\2" text]} {error "$p has no compat-chart markers"}
    set re {(<!-- compat-bars:start -->\n).*?(<!-- compat-bars:end -->)}
    if {![regsub $re $text "\\1[string map {\\ \\\\ & \\&} $h]\\2" text]} {error "$p has no compat-bars markers"}
    dict set result $p $text
    foreach {p link} {README.md https://beetlebug.org/ztk/compatibility/ docs/faq.md compatibility.md} {
        set text [readFile $p]
        set new "$line \[Compatibility\]($link) has each area and each file."
        if {![regsub -line {^On the test suite of Tk\M.*$} $text [string map {\\ \\\\ & \\&} $new] text]} {
            error "$p has no line that starts with \"On the test suite of Tk\""
        }
        dict set result $p $text
    }
    return $result
}

proc readFile {p} {
    global ROOT
    set ch [open [file join $ROOT $p]]
    fconfigure $ch -encoding utf-8
    set text [read $ch]
    close $ch
    return $text
}

set args $argv
# -tag: the release of Tk.
set TAG core-8-6-16
if {[lindex $args 0] eq "-tag"} {
    set TAG [lindex $args 1]
    if {$TAG ni {core-8-6-16 core-9-1-0}} usage
    set args [lrange $args 2 end]
}
set NINE [expr {$TAG eq "core-9-1-0"}]
set WISH_TESTS [file join $ROOT tools [expr {$NINE ? "tksuite-wish91-tests.tsv" : "tksuite-wish-tests.tsv"}]]
# --compare NEW [OLD]: the tests that passed in OLD and do not pass in NEW.
if {[lindex $args 0] eq "--compare" && [llength $args] in {2 3}} {
    set new [lindex $args 1]
    set old [expr {[llength $args] == 3 ? [lindex $args 2] : [file join $ROOT [recordOf $TAG]]}]
    foreach path [list $old $new] which {old new} {
        set n($which) 0
        foreach c [rows $path] {
            lassign $c f kind name detail
            if {$kind eq "pass"} {
                set pass($which,$f/$name) 1
                incr n($which)
            } else {
                set why($which,$f/$name) "$kind: $detail"
            }
        }
    }
    set lost 0
    set gained 0
    foreach k [lsort [array names pass old,*]] {
        set t [string range $k 4 end]
        if {[info exists pass(new,$t)]} continue
        incr lost
        set w [expr {[info exists why(new,$t)] ? $why(new,$t) : "absent"}]
        puts "lost $t: [string range $w 0 200]"
    }
    foreach k [array names pass new,*] {
        if {![info exists pass(old,[string range $k 4 end])]} {incr gained}
    }
    puts "pass: $n(old) before, $n(new) now; $lost lost, $gained new"
    exit [expr {$lost > 0}]
}
if {$args in {--pages --check}} {
    set testsPath [file join $ROOT docs/dev/tksuite-tests.tsv]
    set tests [rows $testsPath]
    set rules [loadRules [file join $ROOT tools/tksuite-buckets.tsv]]
    set wish [loadWish [file join $ROOT tools/tksuite-wish-tests.tsv]]
    set t9 {}
    set p9 [file join $ROOT docs/dev/tksuite9-tests.tsv]
    set w9 [file join $ROOT tools/tksuite-wish91-tests.tsv]
    if {[file exists $p9] && [file exists $w9]} {
        set tests9 [rows $p9]
        set t9 [list $tests9 [classify $rules [loadWish $w9] $tests9]]
    }
    set bad 0
    dict for {p text} [pages $tests [classify $rules $wish $tests] $t9] {
        set path [file join $ROOT $p]
        set old ""
        if {[file exists $path]} {set old [readFile $p]}
        if {$old eq $text} continue
        if {$args eq "--check"} {
            puts "$p differs from `tclsh tools/tksuite-bucket.tcl --pages`"
            set bad 1
        } else {
            set ch [open $path w]
            fconfigure $ch -encoding utf-8
            puts -nonewline $ch $text
            close $ch
            puts "wrote $p"
        }
    }
    if {$args eq "--check"} {
        foreach line [countDrift [rows [file join $ROOT docs/dev/tksuite-files.tsv]] $tests] {
            puts $line
            set bad 1
        }
    }
    exit $bad
}
if {$args eq "--self-test"} {
    selfTest
    exit 0
}
if {[lindex $args 0] eq "--wish" && [llength $args] == 2} {
    if {$NINE} {
        puts "# The result of each test of Tk 9.1.0 in real wish 9.1.0: file, kind,"
        puts "# name, and the constraint of a skip. Made by"
        puts "# `tclsh tools/tksuite-bucket.tcl -tag core-9-1-0 --wish LOGS` from the logs of"
        puts "# `WISH=wish9.1 xvfb-run -a tclsh tools/tk-run.tcl .tk-src/core-9-1-0 WORK LOGS`,"
        puts "# on the wish of tools/tksuite-wish91.tsv."
    } else {
        puts "# The result of each test of Tk 8.6.16 in real wish 8.6.16: file, kind,"
        puts "# name, and the constraint of a skip. Made by"
        puts "# `tclsh tools/tksuite-bucket.tcl --wish LOGS` from the logs of"
        puts "# `xvfb-run -a tclsh tools/tk-run.tcl .tk-src/core-8-6-16 WORK LOGS`, on the"
        puts "# wish of tools/tksuite-wish.tsv."
    }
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
    set testsPath [file join $ROOT docs/dev [expr {$NINE ? "tksuite9-tests.tsv" : "tksuite-tests.tsv"}]]
}
set rules [loadRules [file join $ROOT tools/tksuite-buckets.tsv]]
set wish [loadWish $WISH_TESTS]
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
    if {![info exists areaOf($f)]} {
        # The files of Tk 9.1.0 need no area.
        if {$NINE} continue
        error "tools/tksuite-areas.tsv has no area for $f"
    }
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
