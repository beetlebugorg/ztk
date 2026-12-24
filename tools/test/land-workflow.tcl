# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Tests of the lander (tools/land.tcl) on a false origin: a bare repo in
# a temp folder, with the fake checks of ZTK_LAND_FAKE. GitHub is faked
# by the lander, and a fake gh on the PATH takes the comments.
#
# - a branch on main runs build only, and lands by a merge;
# - a branch that main changed under runs the checks of its areas;
# - a failed check does not land, and the handoff and the file failed
#   record it;
# - a branch that does not merge with main is a conflict;
# - the branches that wait land as one stack;
# - main that moves during the checks gives the result moved;
# - a commit with no valid signature does not land.
#
#   tclsh tools/test/land-workflow.tcl

set top [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set tmp [file join [expr {[info exists env(TMPDIR)] ? $env(TMPDIR) : [info exists env(TEMP)] ? $env(TEMP) : "/tmp"}] land-wf-[pid]]
file delete -force $tmp
file mkdir $tmp
set fails 0
set passes 0
proc check {name got want} {
    if {$got ne $want} {puts "FAIL $name: got {$got}, want {$want}"; incr ::fails} else {puts "ok   $name"; incr ::passes}
}
proc readFile {path} {
    if {![file exists $path]} {return ""}
    set f [open $path]; set t [read $f]; close $f; return $t
}
proc wfile {path text} {file mkdir [file dirname $path]; set f [open $path w]; puts -nonewline $f $text; close $f}
proc g {args} {exec git -C $::wc {*}$args 2>@1}
proc has {text part} {expr {[string first $part $text] >= 0}}

# No git config, cache, worktree, or record of this machine takes part.
set env(GIT_CONFIG_GLOBAL) /dev/null
set env(GIT_CONFIG_NOSYSTEM) 1
set env(HOME) $tmp
set env(DEV_WORKTREES) $tmp
set env(ZTK_ZIG_CACHE) [file join $tmp cache]
set env(DEV_LAND_EVENTS) [file join $tmp events.log]
# The lander asks gh for the milestone and for comments, also with the
# fakes. This gh only records the call.
wfile $tmp/bin/gh "#!/bin/sh\necho \"\$*\" >> '$tmp/gh.log'\nexit 1\n"
file attributes $tmp/bin/gh -permissions 0755
set env(PATH) $tmp/bin:$env(PATH)
set env(ZTK_LAND_FAKE) 0
unset -nocomplain env(ZTK_LAND_FAKE_FAIL) env(ZTK_LAND_FAKE_UNSIGNED) env(ZIG_LOCAL_CACHE_DIR)

set origin [file join $tmp origin.git]
set wc [file join $tmp wc]
set state [file join $wc .git ztk-land]
exec git init -q --bare -b main $origin
proc clone {dir} {
    exec git clone -q $::origin $dir 2>@1
    exec git -C $dir config user.name Test
    exec git -C $dir config user.email test@example.org
    exec git -C $dir config commit.gpgsign false
}
clone $wc
file mkdir $wc/tools
file copy [file join $top tools land.tcl] $wc/tools/land.tcl
set long ""
for {set i 0} {$i < 30} {incr i} {append long "// line $i\n"}
wfile $wc/src/a.zig "// a\n"
wfile $wc/src/long.zig $long
wfile $wc/.gitignore ".zig-cache\n"
g add -A
g commit -q -m Start
g push -q origin HEAD:main

proc mainSha {} {g fetch -q origin; g rev-parse origin/main}
proc onMain {path} {g fetch -q origin; expr {![catch {g cat-file -e origin/main:$path}]}}
# Makes the branch NAME on origin from BASE with the files, gives its tip.
proc branch {name files {base origin/main}} {
    g fetch -q origin
    g checkout -q -B work $base
    foreach {p t} $files {wfile $::wc/$p $t}
    g add -A
    g commit -q -m "Change $name"
    g push -q -f origin work:refs/heads/$name
    g fetch -q origin
    g rev-parse origin/$name
}
# Commits the files to main of origin, with no lander.
proc toMain {subject files} {
    g fetch -q origin
    g checkout -q -B up origin/main
    foreach {p t} $files {wfile $::wc/$p $t}
    g add -A
    g commit -q -m $subject
    g push -q origin up:main
    mainSha
}
proc land {args} {
    set rc [catch {exec tclsh $::wc/tools/land.tcl {*}$args 2>@1} out]
    list $rc $out
}
proc heads {} {lsort [lmap l [split [g ls-remote --heads origin land/*] \n] {string range [lindex $l 1] 16 end}]}
# Deletes each branch land/*, so a case starts with an empty queue.
proc reset {} {
    foreach b [heads] {g push -q origin --delete land/$b}
    g fetch -q --prune origin
    file delete -force $::state/failed $::state/passed
}
# The checks of each run of the output: the line "... on main X, run N (mode): a, b".
proc runs {out} {
    set r {}
    foreach {- mode names} [regexp -all -inline -line {run \d+ \((\w+)\): (.*)$} $out] {
        lappend r [list $mode [string map {, ""} $names]]
    }
    return $r
}
proc failedList {} {split [string trim [readFile $::state/failed]] \n}
proc parents {sha} {g log -1 --format=%P $sha}
# The events of a handoff.
proc events {h} {readFile [file join $h events]}
# The states of the checks on the main of now, as the lander keeps them.
proc greenOnMain {names} {
    set text ""
    foreach n $names {append text "$n ok\n"}
    wfile $::state/main-[mainSha].tsv $text
}
set core {build unit repo cli cli-doc refcheck commands api-index api-parity}

# 1. The fast path: the base of the branch is main.
set base [mainSha]
set tip [branch land/a-fast [list src/b.zig "// b\n"]]
lassign [land -watch -once] rc out
check "fast: exit code" $rc 0
check "fast: build only" [runs $out] {{build build}}
check "fast: main is a merge of the base and the tip" [parents [mainSha]] [list $base $tip]
check "fast: the merge names the branch" [g log -1 --format=%s origin/main] "Merge a-fast: Change land/a-fast"
check "fast: the branch is deleted" [heads] {}
# An old base is fast too when main did not change the files of the branch.
set old [mainSha]
toMain "Another file on main" [list src/other.zig "// other\n"]
branch land/b-old [list src/c.zig "// c\n"] $old
lassign [land -watch -once] rc out
check "fast, old base: build only" [runs $out] {{build build}}
check "fast, old base: it lands" [onMain src/c.zig] 1

# 2. The full path: main changed a file of the branch since its base, with
# no conflict. The checks of the areas run.
reset
set old [mainSha]
toMain "Change the top of long" [list src/long.zig [string map [list "// line 0\n" "// top\n"] $long]]
branch land/c-full [list src/long.zig "$long// end\n"] $old
lassign [land -watch -once] rc out
check "full: exit code" $rc 0
check "full: the checks of core" [runs $out] [list [list full $core]]
check "full: it lands" [has [g show [mainSha]:src/long.zig] "// end"] 1
check "full: the branch is deleted" [heads] {}
# -full takes the checks of a branch on main. A deep file selects each area.
branch land/d-deep [list build.zig "// build\n"]
lassign [land -full -watch -once] rc out
check "deep: every area" [runs $out] [list [list full [concat $core {bindings web ztcl-package theme-contrast package-paths speed buckets site}]]]
check "deep: it lands" [onMain build.zig] 1
# A quiet file selects no area: the checks that always run.
branch land/e-quiet [list docs/dev/note.md "# note\n"]
lassign [land -full -watch -once] rc out
check "quiet: build, unit, repo" [runs $out] {{full {build unit repo}}}
check "quiet: it lands" [onMain docs/dev/note.md] 1

# 3. A failed check. In a full run, unit passes on main, so its failure
# on the branch stops the land. The check job only hands the fail on.
reset
set base [mainSha]
set tip [branch land/f-bad [list src/bad.zig "// bad\n"]]
greenOnMain {unit}
set env(ZTK_LAND_FAKE_FAIL) unit
set h [file join $tmp h-bad]
lassign [land -full -watch -once -handoff $h] rc out
unset env(ZTK_LAND_FAKE_FAIL)
set e [lindex [events $h] 0]
check "bad: the check job ends well" $rc 0
check "bad: the handoff has a refusal" [list [llength [events $h]] [lindex $e 0]] {1 refused}
check "bad: its result" [dict get [lindex $e 2] result] failed
check "bad: the row of unit" [lrange [lsearch -inline -index 0 [dict get [lindex $e 2] rows] unit] 0 1] {unit fail}
check "bad: the checks after unit do not run" [lmap r [dict get [lindex $e 2] rows] {lindex $r 0}] {build unit}
check "bad: the check job records nothing" [failedList] {}
lassign [land -publish $h] rc out
check "bad: publish exit code" $rc 0
check "bad: in the file failed" [failedList] $tip
check "bad: main stays" [mainSha] $base
check "bad: the branch stays" [heads] f-bad
lassign [land -watch -once] rc out
check "bad: the same tip does not run again" [has $out "no branch land/NAME waits"] 1
# The same on the fast path: a failed build.
reset
set tip [branch land/g-build [list src/build-bad.zig "// bad\n"]]
set env(ZTK_LAND_FAKE_FAIL) build
lassign [land -watch -once] rc out
unset env(ZTK_LAND_FAKE_FAIL)
check "bad build: exit code" $rc 1
check "bad build: the words" [has $out "land/g-build failed: the compile check failed (build)"] 1
check "bad build: main stays" [mainSha] $base
check "bad build: in the file failed" [failedList] $tip
# A check that fails on main too does not stop the land.
reset
file delete -force {*}[glob -nocomplain -directory $state main-*]
branch land/h-onmain [list src/onmain.zig "// m\n"]
set env(ZTK_LAND_FAKE_FAIL) unit
lassign [land -full -watch -once] rc out
unset env(ZTK_LAND_FAKE_FAIL)
check "fails on main too: it lands" [list $rc [onMain src/onmain.zig]] {0 1}

# 4. A conflict: the branch and main change the same line.
reset
set old [mainSha]
set base [toMain "a on main" [list src/a.zig "// main\n"]]
set tip [branch land/i-conflict [list src/a.zig "// branch\n"] $old]
set h [file join $tmp h-conflict]
lassign [land -watch -once -handoff $h] rc out
set e [lindex [events $h] 0]
check "conflict: the result" [dict get [lindex $e 2] result] conflict
check "conflict: the words" [has [lindex $e 3] "does not merge with main: a conflict in src/a.zig."] 1
lassign [land -publish $h] rc out
check "conflict: main stays" [mainSha] $base
check "conflict: the branch stays, in the file failed" [list [heads] [failedList]] [list i-conflict $tip]

# 5. A stack of two branches: one run, one merge for each.
foreach {mode flags names} [list build {} {build} full {-full} $core] {
    reset
    set base [mainSha]
    set t1 [branch land/j-one-$mode [list src/one-$mode.zig "// 1\n"]]
    after 1100
    set t2 [branch land/k-two-$mode [list src/two-$mode.zig "// 2\n"]]
    lassign [land {*}$flags -watch -once] rc out
    check "stack $mode: one run" [runs $out] [list [list $mode $names]]
    check "stack $mode: both land" [list $rc [onMain src/one-$mode.zig] [onMain src/two-$mode.zig] [heads]] {0 1 1 {}}
    set m2 [mainSha]
    set m1 [lindex [parents $m2] 0]
    check "stack $mode: a merge for each, oldest first" [list [parents $m1] [lindex [parents $m2] 1]] [list [list $base $t1] $t2]
}

# 6. Main moves during the checks. A second clone, with its own lock and
# worktree, lands a small branch while the first run sleeps.
set wc2 [file join $tmp wc2]
clone $wc2
proc otherLand {name} {
    branch land/$name [list src/$name.zig "// $name\n"]
    set save [array get ::env]
    set ::env(ZTK_LAND_FAKE) 0
    set ::env(DEV_WORKTREES) [file join $::tmp other]
    set ::env(DEV_LAND_EVENTS) [file join $::tmp other-events.log]
    file mkdir $::env(DEV_WORKTREES)
    exec git -C $::wc2 pull -q origin main 2>@1
    set rc [catch {exec tclsh $::wc2/tools/land.tcl land/$name 2>@1} out]
    array set ::env $save
    if {$rc} {error "the other land failed: $out"}
}
# Starts a land, runs the other land once its checks run, gives its exit
# code and output.
proc landWhileMainMoves {seconds other args} {
    file delete -force $::state/logs $::env(DEV_LAND_EVENTS)
    set ::env(ZTK_LAND_FAKE) $seconds
    set ch [open |[list tclsh $::wc/tools/land.tcl {*}$args 2>@1] r]
    set ::env(ZTK_LAND_FAKE) 0
    # The lander makes this folder just before the first check.
    set end [expr {[clock seconds] + 30}]
    while {![file isdirectory $::state/logs]} {
        if {[clock seconds] > $end} {exec kill {*}[pid $ch]; catch {close $ch}; error "no check started"}
        after 100
    }
    otherLand $other
    set out [read $ch]
    set rc [catch {close $ch}]
    list $rc $out
}
# The results of the record of the lander builds: the line
# "HH:MM END ztk ID LANDED SHA MIN" or "HH:MM END ztk ID FAILED WHY MIN".
proc results {} {
    set r {}
    foreach l [split [readFile $::env(DEV_LAND_EVENTS)] \n] {
        if {[lindex $l 1] ne "END"} continue
        lappend r [expr {[lindex $l 4] eq "LANDED" ? "LANDED" : [lindex $l 5]}]
    }
    return $r
}
# A full run with one try: the result is moved, and the branch does not
# land on the old base.
reset
set tip [branch land/l-slow [list src/slow.zig "// s\n"]]
lassign [landWhileMainMoves 1 m-other -full -tries 1 land/l-slow] rc out
check "moved: the result" [results] main-moved
check "moved: exit code" $rc 1
check "moved: the words" [has $out "main moved in each of 1 runs"] 1
check "moved: only the other branch landed" [list [onMain src/m-other.zig] [onMain src/slow.zig]] {1 0}
check "moved: the branch stays" [heads] l-slow
# The lander keeps the pass of the tip, and also counts the tip as failed,
# so -watch does not take it again.
check "moved: the pass is kept" [has [readFile $state/passed] "$tip "] 1
check "moved: the tip is in the file failed" [failedList] $tip
# With more tries, the same run checks again on the new main, and lands.
reset
branch land/n-slow [list src/slow2.zig "// s\n"]
lassign [landWhileMainMoves 1 o-other -full land/n-slow] rc out
check "moved, retry: the words" [has $out "main moved during the checks: merge and check again"] 1
check "moved, retry: two runs" [llength [runs $out]] 2
check "moved, retry: both landed" [list $rc [onMain src/o-other.zig] [onMain src/slow2.zig]] {0 1 1}
# On the fast path, a moved build goes to the full run of the same pass.
reset
branch land/p-slow [list src/slow3.zig "// s\n"]
lassign [landWhileMainMoves 6 q-other -tries 1 land/p-slow] rc out
check "moved, fast: the result of the fast run, then of the full run" [results] {main-moved LANDED}
check "moved, fast: the two runs" [lmap r [runs $out] {lindex $r 0}] {build full}
check "moved, fast: it lands on the new main" [list $rc [onMain src/q-other.zig] [onMain src/slow3.zig]] {0 1 1}
# A handoff of an old base: the publish job does not push it.
reset
branch land/r-held [list src/held.zig "// h\n"]
set h [file join $tmp h-moved]
lassign [land -watch -once -handoff $h] rc out
set base [toMain "Main went on" [list src/went.zig "// w\n"]]
lassign [land -publish $h] rc out
check "moved, publish: the words" [has $out "main moved since the checks"] 1
check "moved, publish: no push" [list [mainSha] [heads] [failedList]] [list $base r-held {}]
set h [file join $tmp h-again]
lassign [land -watch -once -handoff $h] rc out
lassign [land -publish $h] rc out
check "moved, publish: the next pass lands it" [list [onMain src/held.zig] [heads]] {1 {}}

# 7. A commit with no valid signature does not land.
reset
set base [mainSha]
set tip [branch land/s-unsigned [list src/unsigned.zig "// u\n"]]
set env(ZTK_LAND_FAKE_UNSIGNED) [list "Change land/s-unsigned"]
lassign [land -watch -once] rc out
unset env(ZTK_LAND_FAKE_UNSIGNED)
check "unsigned: exit code" $rc 1
check "unsigned: the reason" [has $out "no valid signature: [string range $tip 0 9] (unsigned)"] 1
check "unsigned: main stays" [mainSha] $base
check "unsigned: the branch stays, in the file failed" [list [heads] [failedList]] [list s-unsigned $tip]

file delete -force $tmp
puts "land-workflow: $passes passed, $fails failed"
exit [expr {$fails > 0}]
