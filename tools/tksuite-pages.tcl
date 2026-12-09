# SPDX-License-Identifier: BSD-2-Clause
# Writes docs/compatibility.md: the results of the Tk 8.6.16 test suite
# on ztk, in the layout of the compatibility page of ztcl. The totals,
# the meaning of each result, and the open tests by area and by file.
#
#   tclsh tools/tksuite-pages.tcl [-o docs/compatibility.md]
#
# The input is the files of the last run of tools/tksuite.tcl and
# tools/tksuite-bucket.tcl:
#
#   docs/dev/tksuite-files.tsv   the count of each file (total, pass, ...)
#   docs/dev/tksuite-open.tsv    the bucket of each test that does not pass
#   tools/tksuite-areas.tsv      the area of each file
#
# Each test goes into one result. Pass is the count of the file minus the
# tests of tksuite-open.tsv. The buckets bug, feature, and message apply
# to ztk and are open. The buckets platform, internals, fonts, and tcl do
# not apply. The date and the commit of the run come from the comment of
# tksuite-files.tsv.

set root [file dirname [file dirname [file normalize [info script]]]]
set out [file join $root docs compatibility.md]
if {[lindex $argv 0] eq "-o"} { set out [lindex $argv 1] }

proc readLines {path} {
    set f [open $path]
    set lines [split [string trimright [read $f] \n] \n]
    close $f
    return $lines
}

# Writes a count with a comma for each group of three digits.
proc n {x} {
    regsub -all {\d(?=(\d{3})+$)} $x {&,} x
    return $x
}
proc pct {a b} {
    if {$b == 0} { return - }
    format "%.1f %%" [expr {100.0 * $a / $b}]
}

set open_buckets {bug feature message}
set na_buckets {internals tcl platform fonts}

# The files: total, and the comment of the run.
set files {}
set run ""
foreach line [readLines [file join $root docs dev tksuite-files.tsv]] {
    if {[string match #* $line]} { append run " " [string trim [string range $line 1 end]]; continue }
    lassign [split $line \t] fname total
    dict set files $fname total $total
    foreach b [concat pass $open_buckets $na_buckets] { dict set files $fname $b 0 }
}
regexp {on (\d{4}-\d\d-\d\d) at commit (\w+)} $run - date commit

set areas {}
foreach line [readLines [file join $root tools tksuite-areas.tsv]] {
    if {[string match #* $line] || $line eq ""} continue
    lassign [split $line \t] fname area
    dict set areas $fname $area
}

foreach line [lrange [readLines [file join $root docs dev tksuite-open.tsv]] 1 end] {
    lassign [split $line \t] fname kind name count bucket
    if {![dict exists $files $fname]} continue
    if {$bucket ni [concat $open_buckets $na_buckets]} { set bucket [expr {$kind eq "skip" ? "feature" : "bug"}] }
    dict set files $fname $bucket [expr {[dict get $files $fname $bucket] + $count}]
}

# Pass, apply, and open of each file, and the sums.
set sum [dict create total 0 pass 0 apply 0 open 0 na 0]
foreach b [concat $open_buckets $na_buckets] { dict set sum $b 0 }
dict for {fname d} $files {
    set na 0
    foreach b $na_buckets { incr na [dict get $d $b] }
    set op 0
    foreach b $open_buckets { incr op [dict get $d $b] }
    set pass [expr {[dict get $d total] - $na - $op}]
    if {$pass < 0} { set pass 0 }
    dict set files $fname pass $pass
    dict set files $fname apply [expr {$pass + $op}]
    dict set files $fname open $op
    dict set files $fname na $na
    foreach k [concat total pass apply open na $open_buckets $na_buckets] {
        dict set sum $k [expr {[dict get $sum $k] + [dict get $files $fname $k]}]
    }
}

set all [dict get $sum total]
set o {}
lappend o "# Compatibility" ""
lappend o "ztk runs the test suite of Tk 8.6.16: [n [dict size $files]] files with [n $all] tests, on the headless backend with the classic theme. The run is from $date, at commit `$commit`. [n [dict get $sum na]] of the tests do not apply to ztk. Of the [n [dict get $sum apply]] tests that apply, [n [dict get $sum pass]] pass ([pct [dict get $sum pass] [dict get $sum apply]]) and [n [dict get $sum open]] are open." ""
lappend o "A test is open when it applies and does not pass. Each open test is a bug, a missing feature, or a message that differs. \[Differences from Tk\](differences.md) gives the differences that a script can see, and the \[Tcl compatibility of ztcl\](https://beetlebug.org/ztcl/compatibility/) gives the results of the language." ""
lappend o "## Totals" ""
lappend o "| Tests | Count | Share of all tests |" "|---|--:|--:|"
lappend o "| All tests | [n $all] | 100 % |"
foreach {label key} {"Tests that apply" apply Pass pass Open open "Do not apply" na} {
    lappend o "| $label | [n [dict get $sum $key]] | [pct [dict get $sum $key] $all] |"
}
lappend o ""
lappend o "## What each result means" ""
lappend o "| Result | Applies | Meaning | Tests |" "|---|---|---|--:|"
lappend o "| Pass | Yes | The test passes. | [n [dict get $sum pass]] |"
lappend o "| Bug | Yes | A bug in ztk. | [n [dict get $sum bug]] |"
lappend o "| Missing feature | Yes | ztk does not have the command, the option, or the behavior yet. A test that did not run because its file stopped early counts here too. | [n [dict get $sum feature]] |"
lappend o "| Message differs | Yes | The error message or the `-errorcode` differs from wish. | [n [dict get $sum message]] |"
lappend o "| Other platform | No | The test is for Windows or macOS (Aqua), or needs a property of a real X11 display. | [n [dict get $sum platform]] |"
lappend o "| Tk internals | No | The test needs a C test command of the Tk test binary. | [n [dict get $sum internals]] |"
lappend o "| Exact fonts | No | The test needs the exact X fonts or the metrics of one font. ztk has its own fonts. | [n [dict get $sum fonts]] |"
lappend o "| Skipped by wish too | No | wish 8.6.16 skips or fails the test too. | [n [dict get $sum tcl]] |"
lappend o ""

set cols "| Apply | Pass | Bug | Missing feature | Message differs | Pass % |"
set rule "|--:|--:|--:|--:|--:|--:|"
proc row {d} {
    format "| %s | %s | %s | %s | %s | %s |" [n [dict get $d apply]] [n [dict get $d pass]] \
        [n [dict get $d bug]] [n [dict get $d feature]] [n [dict get $d message]] \
        [pct [dict get $d pass] [dict get $d apply]]
}

# The areas, with the most open tests first.
set byArea {}
dict for {fname d} $files {
    set a [expr {[dict exists $areas $fname] ? [dict get $areas $fname] : "Other"}]
    if {![dict exists $byArea $a]} {
        dict set byArea $a [dict create files 0 apply 0 pass 0 open 0 bug 0 feature 0 message 0]
    }
    dict set byArea $a files [expr {[dict get $byArea $a files] + 1}]
    foreach k {apply pass open bug feature message} {
        dict set byArea $a $k [expr {[dict get $byArea $a $k] + [dict get $d $k]}]
    }
}
proc byOpen {dd a b} {
    set x [dict get $dd $a open]
    set y [dict get $dd $b open]
    if {$x != $y} { return [expr {$y - $x}] }
    string compare $a $b
}
lappend o "## Open tests by area" ""
lappend o "The table has the areas with the most open tests first." ""
lappend o "| Area | Files $cols" "|---|--:$rule"
foreach a [lsort -command [list byOpen $byArea] [dict keys $byArea]] {
    lappend o "| $a | [dict get $byArea $a files] [row [dict get $byArea $a]]"
}
lappend o ""
lappend o "## Open tests by file" ""
lappend o "The table has the files with the most open tests first. A file with no test that applies has a dash in the column Pass %." ""
lappend o "| File | Area $cols" "|---|---$rule"
foreach fname [lsort -command [list byOpen $files] [dict keys $files]] {
    set a [expr {[dict exists $areas $fname] ? [dict get $areas $fname] : "Other"}]
    lappend o "| `$fname` | $a [row [dict get $files $fname]]"
}
lappend o ""
lappend o "## Run the suite again" ""
lappend o "The repository has no copy of the Tk tests. `tools/fetch-tk.tcl` downloads the tag `core-8-6-16`. Then:" ""
lappend o "```sh"
lappend o "tclsh tools/tksuite.tcl -j 8 -o docs/dev/tksuite-files.tsv -p docs/dev/tksuite-tests.tsv"
lappend o "tclsh tools/tksuite-bucket.tcl -o docs/dev/tksuite-open.tsv"
lappend o "tclsh tools/tksuite-pages.tcl"
lappend o "```" ""
lappend o "`docs/dev/tksuite-tests.tsv` has each test with its result, and `docs/dev/tksuite-open.tsv` gives each open test its bucket and a reason."

set f [open $out w]
puts $f [join $o \n]
close $f
puts "wrote $out: [n [dict get $sum pass]] of [n [dict get $sum apply]] pass"
