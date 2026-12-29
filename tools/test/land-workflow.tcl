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
# - a commit with no valid signature does not land;
# - the parts of a full run have each check between them, and a part with
#   no result, with a failure, or with another main stops the land;
# - in a check job, a branch refused before its first check does not end
#   the pass.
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
set core {build unit repo bloat cli cli-doc refcheck commands samples api-index api-parity debug}

# 1. The fast path: the branch is on main. The lander moves main forward to
# the tip. No merge commit: main becomes the tip, with its own author and
# signature (ztk#2568).
set base [mainSha]
set tip [branch land/a-fast [list src/b.zig "// b\n"]]
lassign [land -watch -once] rc out
check "fast: exit code" $rc 0
check "fast: build only" [runs $out] {{build build}}
check "fast: main is the tip" [mainSha] $tip
check "fast: no merge, the base stays below the tip" [parents [mainSha]] $base
check "fast: main keeps the subject of the branch" [g log -1 --format=%s origin/main] "Change land/a-fast"
check "fast: the branch is deleted" [heads] {}
# An old base does not fast-forward, even when main did not change the files
# of the branch: the lander asks the author to bring it onto the newest main.
set old [mainSha]
toMain "Another file on main" [list src/other.zig "// other\n"]
set tip [branch land/b-old [list src/c.zig "// c\n"] $old]
lassign [land -watch -once] rc out
check "fast, old base: exit code" $rc 1
check "fast, old base: it does not land" [onMain src/c.zig] 0
check "fast, old base: the words" [has $out "bring land/b-old onto the newest main"] 1
check "fast, old base: the branch stays, in the file failed" [list [heads] [failedList]] [list b-old $tip]

# 2. A branch whose base is an old main changed a file that main also
# changed. It is not a fast-forward, so the lander asks the author to rebase
# at once, before the first check, and makes no merge (ztk#2568).
reset
set old [mainSha]
toMain "Change the top of long" [list src/long.zig [string map [list "// line 0\n" "// top\n"] $long]]
set tip [branch land/c-full [list src/long.zig "$long// end\n"] $old]
lassign [land -watch -once] rc out
check "full: exit code" $rc 1
check "full: no check runs before the refusal" [runs $out] {}
check "full: it does not land" [has [g show [mainSha]:src/long.zig] "// end"] 0
check "full: the words" [has $out "bring land/c-full onto the newest main"] 1
check "full: the branch stays, in the file failed" [list [heads] [failedList]] [list c-full $tip]
# A branch on main runs the full checks and fast-forwards. -full takes the
# checks of a branch on main. A deep file selects each area.
reset
branch land/d-deep [list build.zig "// build\n"]
lassign [land -full -watch -once] rc out
check "deep: every area" [runs $out] [list [list full [concat $core {bindings web ztcl-package theme-contrast package-paths lander buckets site}]]]
check "deep: it lands" [onMain build.zig] 1
# A quiet file selects no area: the checks that always run.
branch land/e-quiet [list docs/dev/note.md "# note\n"]
lassign [land -full -watch -once] rc out
check "quiet: build, unit, repo, bloat" [runs $out] {{full {build unit repo bloat}}}
check "quiet: it lands" [onMain docs/dev/note.md] 1
# A deep file runs the full checks even with no -full, then fast-forwards.
branch land/f-deepfast [list build.zig "// deepfast\n"]
lassign [land -watch -once] rc out
check "deep, no -full: every area" [runs $out] [list [list full [concat $core {bindings web ztcl-package theme-contrast package-paths lander buckets site}]]]
check "deep, no -full: it lands" [onMain build.zig] 1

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

# 4. A branch that conflicts with main is on an old base, so it is not a
# fast-forward: the lander asks for a rebase before any merge, and the
# rebase surfaces the conflict for the author (ztk#2568).
reset
set old [mainSha]
set base [toMain "a on main" [list src/a.zig "// main\n"]]
set tip [branch land/i-conflict [list src/a.zig "// branch\n"] $old]
set h [file join $tmp h-conflict]
lassign [land -watch -once -handoff $h] rc out
set e [lindex [events $h] 0]
check "conflict: the result" [dict get [lindex $e 2] result] refuse
check "conflict: the words" [has [lindex $e 3] "bring land/i-conflict onto the newest main"] 1
lassign [land -publish $h] rc out
check "conflict: main stays" [mainSha] $base
check "conflict: the branch stays, in the file failed" [list [heads] [failedList]] [list i-conflict $tip]

# 5. Two branches pushed together. The lander moves main forward to one tip,
# so it lands the first and asks the author to bring the second onto the new
# main. One branch at a time, no stack, no merge (ztk#2568).
foreach {mode flags names} [list build {} {build} full {-full} $core] {
    reset
    set base [mainSha]
    set t1 [branch land/j-one-$mode [list src/one-$mode.zig "// 1\n"]]
    after 1100
    set t2 [branch land/k-two-$mode [list src/two-$mode.zig "// 2\n"]]
    lassign [land {*}$flags -watch -once] rc out
    check "stack $mode: one run, the second refuses before its check" [runs $out] [list [list $mode $names]]
    check "stack $mode: the first lands, the second waits" [list $rc [onMain src/one-$mode.zig] [onMain src/two-$mode.zig] [heads]] [list 1 1 0 k-two-$mode]
    check "stack $mode: main is the first tip, no merge" [list [mainSha] [parents [mainSha]]] [list $t1 $base]
    check "stack $mode: the second is asked to rebase" [has $out "bring land/k-two-$mode onto the newest main"] 1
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
# Main moves during a run: the branch no longer has main below it, so the
# lander asks the author to bring it onto the newest main. No retry, no
# salvage: a moved main does not land on the old base (ztk#2568).
reset
set tip [branch land/l-slow [list src/slow.zig "// s\n"]]
lassign [landWhileMainMoves 1 m-other -full -tries 1 land/l-slow] rc out
check "moved: the result" [results] bring-onto-main
check "moved: exit code" $rc 1
check "moved: the words" [has $out "bring land/l-slow onto the newest main"] 1
check "moved: only the other branch landed" [list [onMain src/m-other.zig] [onMain src/slow.zig]] {1 0}
check "moved: the branch stays, in the file failed" [list [heads] [failedList]] [list l-slow $tip]
# More tries do not help: a moved main is not a fast-forward, so the lander
# asks for a rebase after the first run, with no second run.
reset
set tip [branch land/n-slow [list src/slow2.zig "// s\n"]]
lassign [landWhileMainMoves 1 o-other -full land/n-slow] rc out
check "moved, no retry: the words" [has $out "bring land/n-slow onto the newest main"] 1
check "moved, no retry: one run" [llength [runs $out]] 1
check "moved, no retry: only the other lands, n-slow waits" [list $rc [onMain src/o-other.zig] [onMain src/slow2.zig] [heads]] [list 1 1 0 n-slow]
# On the fast path too, a moved build asks for a rebase.
reset
set tip [branch land/p-slow [list src/slow3.zig "// s\n"]]
lassign [landWhileMainMoves 6 q-other -tries 1 land/p-slow] rc out
check "moved, fast: the result" [results] bring-onto-main
check "moved, fast: one build run" [lmap r [runs $out] {lindex $r 0}] build
check "moved, fast: only the other lands, p-slow waits" [list $rc [onMain src/q-other.zig] [onMain src/slow3.zig] [heads]] [list 1 1 0 p-slow]
# A handoff whose main moved before the publish: the publish asks for a
# rebase, and the branch stays in the file failed.
reset
set tip [branch land/r-held [list src/held.zig "// h\n"]]
set h [file join $tmp h-moved]
lassign [land -watch -once -handoff $h] rc out
set base [toMain "Main went on" [list src/went.zig "// w\n"]]
lassign [land -publish $h] rc out
check "moved, publish: the words" [has $out "bring land/r-held onto the newest main"] 1
check "moved, publish: it refuses, the branch stays in failed" [list [mainSha] [heads] [failedList]] [list $base r-held $tip]
# The next pass still asks for a rebase: the branch is on the old base until
# the author brings it onto the new main.
set h [file join $tmp h-again]
lassign [land -watch -once -handoff $h] rc out
lassign [land -publish $h] rc out
check "moved, publish: the next pass still asks for a rebase" [list [onMain src/held.zig] [heads]] {0 r-held}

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

# 8. While a full check is in flight (ZTK_LAND_FULL=1) the fast lane waits,
# code and text alike. It does not move main under the full run. The branch
# stays, with no "failed" on it. A full run lands anyway.
reset
set env(ZTK_LAND_FULL) 1
set tip [branch land/t-fastcode [list src/fc.zig "// fc\n"]]
lassign [land -watch -once] rc out
check "hold: a full in flight holds the fast code land" [onMain src/fc.zig] 0
check "hold: the branch waits, not failed" [list $rc [heads] [failedList]] [list 0 t-fastcode {}]
check "hold: the words" [has $out "a full check is in flight"] 1
reset
branch land/u-text [list docs/dev/note2.md "# n\n"]
lassign [land -watch -once] rc out
check "hold: text waits too" [list [onMain docs/dev/note2.md] [heads]] {0 u-text}
reset
branch land/v-deep [list build.zig "// v\n"]
lassign [land -full -watch -once] rc out
check "hold: the full run lands anyway" [onMain build.zig] 1
set env(ZTK_LAND_FULL) 0
reset
branch land/w-fast [list src/wf.zig "// wf\n"]
lassign [land -watch -once] rc out
check "hold: with no full in flight, the fast land lands" [onMain src/wf.zig] 1
unset env(ZTK_LAND_FULL)

# A host asks GitHub if a full check runs, and CI does not, as the order of
# its jobs says it. ZTK_LAND_FULL above hides that question, so here a gh
# answers it, with no fakes of the lander.
proc inFlight {ci job} {
    wfile $::tmp/gh2/gh "#!/bin/sh\ncase \"\$*\" in\n*'runs?per_page'*) echo 77;;\n*runs/77/jobs*) $job;;\nesac\n"
    file attributes $::tmp/gh2/gh -permissions 0755
    wfile $::tmp/ask.tcl "set argv0 ask\nsource [list $::wc/tools/land.tcl]\nputs \"<\[land::fullInFlight\]>\"\n"
    set env [list PATH=$::tmp/gh2:$::env(PATH)]
    if {$ci} {lappend env GITHUB_ACTIONS=true}
    lindex [split [exec env -u GITHUB_ACTIONS -u ZTK_LAND_FAKE {*}$env [info nameofexecutable] $::tmp/ask.tcl] \n] end
}
check "in flight: a host sees the full check of CI" [inFlight 0 "echo 'Check the branches land/* (a full run)'"] <77>
check "in flight: a publish job is no full check" [inFlight 0 "echo 'Push and comment (a full run)'"] <>
check "in flight: with no answer the host waits" [inFlight 0 "exit 1"] <unknown>
check "in flight: a job of CI does not ask" [inFlight 1 "echo 'Check the branches land/* (a full run)'"] <>

# 9. A branch that merges main into itself: the lander asks for a rebase in
# place of the merge, before any check (ztk#2568).
reset
set old [mainSha]
toMain "Main moved for the merge-main test" [list src/mm.zig "// mm\n"]
set main [mainSha]
g fetch -q origin
g checkout -q -B work $old
wfile $wc/src/mmw.zig "// mmw\n"
g add -A
g commit -q -m "Change mergemain"
g merge -q --no-ff -m "Merge main into mergemain" $main
g push -q -f origin work:refs/heads/land/x-mergemain
g fetch -q origin
set tip [g rev-parse origin/land/x-mergemain]
lassign [land -watch -once] rc out
check "merge-main: it refuses" [list $rc [onMain src/mmw.zig]] {1 0}
check "merge-main: no check runs" [runs $out] {}
check "merge-main: the words" [has $out "merges main into itself"] 1
check "merge-main: the branch stays" [heads] x-mergemain

# A merge of REF into the branch with its list of commits (ztk#2602).
proc listedMerge {title ref} {
    set list [g log --reverse --no-merges "--format=- %h %s (%an)" HEAD..$ref]
    g merge -q --no-ff -m "$title\n\n$list" $ref
}

# 9b. A train: two branches from an older main, each merged into the newest
# main. Main is the first parent, so it lands, and both commits stay as they
# are.
reset
set old [mainSha]
toMain "Main moved for the train test" [list src/tr.zig "// tr\n"]
g fetch -q origin
set tips {}
foreach n {one two} {
    g checkout -q -B train-$n $old
    wfile $wc/src/tr-$n.zig "// $n\n"
    g add -A
    g commit -q -m "Change train $n"
    lappend tips [g rev-parse HEAD]
}
g checkout -q -B work [mainSha]
foreach n {one two} {listedMerge "Merge train-$n: Change train $n" train-$n}
g push -q -f origin work:refs/heads/land/x-train
g fetch -q origin
lassign [land -watch -once] rc out
check "train: both branches land" [list [onMain src/tr-one.zig] [onMain src/tr-two.zig]] {1 1}
g fetch -q origin
check "train: the commits stay as they are" [lmap t $tips {catch {g merge-base --is-ancestor $t [mainSha]}}] {0 0}

# 9c. In a check job (-handoff), a branch that is refused before its first
# check does not end the pass: the job goes on to the next branch, and the
# pass stops after the first branch with a check. Else an old branch that
# merges main took the pass, and no pass came after it for an hour.
reset
set old [mainSha]
toMain "Main moved for the pass test" [list src/ps.zig "// ps\n"]
set main [mainSha]
g fetch -q origin
g checkout -q -B work $old
wfile $wc/build.zig "// pass-merge\n"
g add -A
g commit -q -m "Change passmerge"
g merge -q --no-ff -m "Merge main into passmerge" $main
g push -q -f origin work:refs/heads/land/p-merge
after 1100
set good [branch land/q-good [list build.zig "// pass-good\n"]]
after 1100
set later [branch land/r-later [list build.zig "// pass-later\n" src/later.zig "// later\n"]]
set h [file join $tmp h-pass]
lassign [land -watch -once -handoff $h -only full] rc out
set ev [events $h]
check "pass: the check job ends well" $rc 0
check "pass: the refusal, then the branch with checks" [lmap e $ev {list [lindex $e 0] [expr {[lindex $e 0] eq "refused" ? [dict get [lindex $e 1] ref] : [dict get [lindex [lindex $e 1] 0] ref]}]}] {{refused land/p-merge} {landed land/q-good}}
check "pass: no check of the branch after it" [has $out "land/r-later"] 0
lassign [land -publish $h] rc out
check "pass: the good one lands, the merge stays in the file failed" [list [mainSha] [lsort [heads]] [llength [failedList]]] [list $good {p-merge r-later} 1]
# A failed check still ends the pass.
reset
greenOnMain {unit}
branch land/s-bad [list build.zig "// s-bad\n"]
after 1100
branch land/t-next [list src/t-next.zig "// t\n" build.zig "// t-next\n"]
set env(ZTK_LAND_FAKE_FAIL) unit
set h [file join $tmp h-pass2]
lassign [land -watch -once -handoff $h -only full] rc out
unset env(ZTK_LAND_FAKE_FAIL)
check "pass: a failed check ends the pass" [lmap e [events $h] {list [lindex $e 0] [dict get [lindex $e 1] ref]}] {{refused land/s-bad}}

# 9d. The lock of -publish (ztk#2601): a branch that changes .github/,
# tools/land.tcl, or another file of the guard of the door of the hub
# does not land at GitHub, also when its checks pass. A workflow with a
# new name, and one that is only deleted, count too.
reset
toMain "Two workflows, landed by hand" [list .github/workflows/old.yml "name: old\n" .github/workflows/two.yml "name: two\n"]
proc changed {name script} {
    g fetch -q origin
    g checkout -q -B work origin/main
    eval $script
    g add -A
    g commit -q -m "Change $name"
    g push -q -f origin work:refs/heads/$name
    g fetch -q origin
    g rev-parse origin/$name
}
set i 0
foreach {label script file} {
    "a new workflow" {wfile $::wc/.github/workflows/new.yml "name: new\n"} .github/workflows/new.yml
    "a changed workflow" {wfile $::wc/.github/workflows/old.yml "name: changed\n"} .github/workflows/old.yml
    "a file of .github/actions" {wfile $::wc/.github/actions/a/action.yml "name: a\n"} .github/actions/a/action.yml
    "the lander" {wfile $::wc/tools/land.tcl "[readFile $::wc/tools/land.tcl]# more\n"} tools/land.tcl
    "a deleted workflow" {g rm -q .github/workflows/old.yml} .github/workflows/old.yml
    "a workflow with a new name" {g mv .github/workflows/two.yml .github/workflows/three.yml} .github/workflows/three.yml
    "a workflow with a letter outside of ASCII" {wfile $::wc/.github/workflows/\u00e9.yml "name: e\n"} .github/workflows/\u00e9.yml
    "a workflow with a quote in its name" {wfile $::wc/.github/workflows/a\"b.yml "name: q\n"} .github/workflows/a\"b.yml
    "a file of handoff/" {wfile $::wc/handoff/events "landed\n"} handoff/events
    "a program in zig-out/, which .gitignore names" {wfile $::wc/zig-out/bin/ztk "#!/bin/sh\n"; g add -f zig-out/bin/ztk} zig-out/bin/ztk
    "a file of .dev/" {wfile $::wc/.dev/lander/x "x\n"} .dev/lander/x
    "dev" {wfile $::wc/dev "#!/bin/sh\n"} dev
    "a file of tools/dev/" {wfile $::wc/tools/dev/x.tcl "# x\n"} tools/dev/x.tcl
} {
    incr i
    reset
    set base [mainSha]
    set tip [changed land/lock-$i $script]
    set h [file join $tmp h-lock-$i]
    # Both ways: git quotes a name with a letter outside of ASCII, and the
    # choice of the way then takes the fast path.
    lassign [land -watch -once -handoff $h] rc out
    check "lock, $label: the checks pass" [lindex [events $h] 0 0] landed
    lassign [land -publish $h] rc out
    check "lock, $label: main stays" [mainSha] $base
    check "lock, $label: the reason" [string match "*it changes*`$file`*lands only by hand*" $out] 1
    check "lock, $label: in the file failed" [failedList] $tip
    if {$file eq ".github/workflows/three.yml"} {set renamed $out}
    g checkout -q main
}
check "lock: a new name counts both files" [has $renamed "`.github/workflows/two.yml`"] 1
reset
set ok [branch land/lock-ok [list build.zig "// lock-ok\n"]]
set h [file join $tmp h-lock-ok]
lassign [land -watch -once -handoff $h -only full] rc out
lassign [land -publish $h] rc out
check "lock: a branch of code lands" [mainSha] $ok

# 9e. A branch whose tip main has already: an old one that nobody deleted.
# No pass takes it, and it is not in the file failed (ztk#2601).
reset
g push -q origin refs/remotes/origin/main:refs/heads/land/z-old
g push -q origin refs/remotes/origin/main~1:refs/heads/land/z-older
lassign [land -watch -once] rc out
check "on main: no pass" [list $rc [has $out "no branch land/NAME waits"]] {0 1}
check "on main: not in the file failed" [readFile $state/failed] {}
lassign [land -waiting] rc out
check "on main: -waiting names none" $rc 0
set new [branch land/z-new [list src/z-new.zig "// z\n"]]
lassign [land -watch -once] rc out
check "on main: a new branch beside them lands" [list [onMain src/z-new.zig] [lsort [heads]]] {1 {z-old z-older}}
reset

# 9f. A merge lists the commits that it merges (ztk#2602): with no list the
# train does not land, in a pass and in -publish. With more than 50
# commits the first 50 are enough.
# LISTED is the number of lines of the list, 0 for none.
proc unlistedTrain {name n {listed 0}} {
    reset
    set old [mainSha]
    toMain "Main moved for $name" [list src/$name.zig "// $name\n"]
    g fetch -q origin
    g checkout -q -B side-$name $old
    for {set i 1} {$i <= $n} {incr i} {
        wfile $::wc/src/$name-$i.zig "// $i\n"
        g add -A
        g commit -q -m "Change $name $i"
    }
    g checkout -q -B work [mainSha]
    if {$listed} {
        set list [lrange [split [g log --reverse --no-merges "--format=- %h %s (%an)" HEAD..side-$name] \n] 0 $listed-1]
        g merge -q --no-ff -m "Merge side-$name: Change $name\n\n[join $list \n]\n- and [expr {$n - $listed}] more" side-$name
    } else {
        g merge -q --no-ff -m "Merge side-$name: Change $name" side-$name
    }
    g push -q -f origin work:refs/heads/land/$name
    g fetch -q origin
    g rev-parse origin/land/$name
}
set tip [unlistedTrain x-nolist 2]
set base [mainSha]
lassign [land -watch -once] rc out
check "no list: it does not land" [list [mainSha] [onMain src/x-nolist-1.zig]] [list $base 0]
check "no list: the words" [has $out "a merge does not list the commits that it merges: [string range [g rev-parse $tip] 0 9] (2 not named)"] 1
check "no list: how to write it" [has $out {--format="- %h %s (%an)"}] 1
set tip [unlistedTrain x-nolist-gh 2]
set base [mainSha]
set h [file join $tmp h-nolist]
lassign [land -watch -once -handoff $h] rc out
check "no list, at GitHub: the checks pass" [lindex [events $h] 0 0] landed
lassign [land -publish $h] rc out
check "no list, at GitHub: main stays" [mainSha] $base
check "no list, at GitHub: the reason" [has $out "a merge does not list the commits that it merges"] 1
check "no list, at GitHub: in the file failed" [failedList] $tip
g checkout -q main
# A list that names only some of them.
reset
set old [mainSha]
toMain "Main moved for the half list" [list src/half.zig "// half\n"]
g fetch -q origin
g checkout -q -B side-half $old
foreach i {1 2 3} {wfile $wc/src/half-$i.zig "// $i\n"; g add -A; g commit -q -m "Change half $i"}
g checkout -q -B work [mainSha]
set first [g log --reverse --no-merges "--format=- %h %s (%an)" HEAD..side-half]
g merge -q --no-ff -m "Merge side-half: Change half\n\n[lindex [split $first \n] 0]" side-half
g push -q -f origin work:refs/heads/land/x-half
g fetch -q origin
lassign [land -watch -once] rc out
check "half list: it does not land" [onMain src/half-1.zig] 0
check "half list: the number" [has $out "(2 not named)"] 1
# 51 commits: the first 50 in the list are enough.
unlistedTrain x-many 51 50
lassign [land -watch -once] rc out
check "51 commits, 50 listed: it lands" [list [onMain src/x-many-1.zig] [onMain src/x-many-51.zig]] {1 1}
g checkout -q main

# 10. land.yml runs one at a time, and its jobs run in a row: the whole
# workflow has one concurrency group, no job has its own, and check-full
# needs publish-fast, so the full check takes the main the fast push left
# (ztk#2568).
set yml [readFile [file join [file dirname [info script]] .. .. .github workflows land.yml]]
check "workflow: a concurrency group at the top" [regexp -line {^concurrency:$} $yml] 1
check "workflow: the group is ztk-land" [regexp -line {^  group: ztk-land$} $yml] 1
check "workflow: no per-job concurrency group" [regexp {group: ztk-land-} $yml] 0
check "workflow: check-full needs publish-fast" [regexp {needs: \[waits, publish-fast\]} $yml] 1

# The key of the lander: only the two publish jobs name the environment
# lander and read LANDER_KEY, each pushes over SSH with GitHub's host key
# fixed, and removes the key at its end. The push of the key starts Main
# check and Docs, so no job starts them.
proc jobsOf {yml} {
    set body [string range $yml [string first "\njobs:\n" $yml] end]
    set at [regexp -all -inline -indices -line {^  ([a-z-]+):$} $body]
    set jobs {}
    for {set k 0} {$k < [llength $at]} {incr k 2} {
        set from [lindex $at $k 0]
        set to [expr {$k + 2 < [llength $at] ? [lindex $at $k+2 0] - 1 : "end"}]
        dict set jobs [string range $body {*}[lindex $at $k+1]] [string range $body $from $to]
    }
    return $jobs
}
set jobs [jobsOf $yml]
proc jobsWith {jobs pattern} {lsort [dict keys [dict filter $jobs script {k v} {regexp -- $pattern $v}]]}
check "workflow: the jobs" [lsort [dict keys $jobs]] {check-fast check-full publish-fast publish-full state-fast state-full waiting waits}
# A cache can come from a job that runs the code of a branch, and its
# unpack can write any file: no job with the key restores one, or sets up
# Zig (its cache). The state comes from a job with no key, as an artifact.
check "workflow: no job with the key restores a cache" [jobsWith $jobs {\n    environment: lander\n.*actions/cache(/restore)?@}] {}
check "workflow: no job with the key sets up Zig" [jobsWith $jobs {\n    environment: lander\n.*setup-zig}] {}
check "workflow: the jobs of the state can only read" [jobsWith $jobs {\n    permissions:\n      contents: read\n    steps:\n      - name: Restore the state of the lander\n}] {state-fast state-full}
foreach j {fast full} {
    set v [dict get $jobs publish-$j]
    check "workflow: publish-$j needs state-$j" [regexp "\n    needs: \\\[check-$j, state-$j\\\]\n" $v] 1
    check "workflow: publish-$j loads the state into a folder of its own" [regexp {name: land-state-[a-z]+\n          path: \$\{\{ runner\.temp \}\}/land-state\n} $v] 1
}
check "workflow: only the publish jobs have the environment lander" [jobsWith $jobs {\n    environment: lander\n}] {publish-fast publish-full}
check "workflow: only the publish jobs read LANDER_KEY" [jobsWith $jobs {LANDER_KEY}] {publish-fast publish-full}
check "workflow: LANDER_KEY comes from the secrets" [regexp -all {\$\{\{ secrets\.LANDER_KEY \}\}} $yml] 2
check "workflow: no job starts Main check or Docs" [regexp {gh workflow run (main-check|docs)\.yml} $yml] 0
foreach j {publish-fast publish-full} {
    set v [dict get $jobs $j]
    check "workflow: $j pushes over SSH" [regexp {git remote set-url --push origin "git@github\.com:} $v] 1
    check "workflow: $j knows the host key of GitHub" [list [regexp {StrictHostKeyChecking=yes} $v] [regexp {github\.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl} $v]] {1 1}
    set key [string first "Push with the key of the lander" $v]
    check "workflow: $j has the key before its push" [expr {$key >= 0 && $key < [string first "Push the stack and comment" $v]}] 1
    check "workflow: $j removes the key at its end" [regexp {Remove the key of the lander\n        if: always\(\)\n[^\n]*\n[^\n]*rm -f "\$RUNNER_TEMP/lander-key"} $v] 1
}

# 11. A full run in parts (-part): jobs of the workflow at the same time,
# each with a file NAME.PART.land, that the publish job puts together.
set landTcl [file join $wc tools land.tcl]
# The value of a script in the namespace land of the lander.
proc inLand {script} {exec tclsh << "set argv0 none; set argv {}; source [list $::landTcl]; puts \[namespace eval land [list $script]\]"}
set parts [inLand partNames]
set deepChecks [concat $core {bindings web ztcl-package theme-contrast package-paths lander buckets site}]
# Runs the parts NAMES with the handoff H, as the jobs of the workflow do. Gives the checks of each part, as NAME CHECKS, and its output in ::said.
proc runParts {h names} {
    set r {}
    foreach p $names {
        lassign [land -watch -once -handoff $h -only full -limit 60 -part $p] rc ::said($p)
        if {$rc} {lappend r $p "exit $rc: $::said($p)"; continue}
        lappend r $p [lindex [runs $::said($p)] 0 1]
    }
    return $r
}
proc ghCount {what} {regexp -all -line $what [readFile $::tmp/gh.log]}

check "parts: no check has two parts" [inLand {set all [concat {*}[dict values $parts]]; expr {[llength $all] == [llength [lsort -unique $all]]}}] 1
check "parts: a check in no part is in main" [inLand {ofPart {build unit new-check web} main}] {build new-check}
check "parts: unit makes its own programs, so its part has no build" [inLand {ofPart {build unit repo} unit}] unit
check "parts: a check with its own program, beside another, builds" [inLand {set ownBuild {speed web}; set parts {x {speed site}}; ofPart {build speed site} x}] {build speed site}
check "parts: a part with none of the checks runs none" [inLand {ofPart {build unit} web}] {}

reset
set tip [branch land/y-parts [list build.zig "// parts\n"]]
set h [file join $tmp h-parts]
set ran [runParts $h $parts]
set all {}
set noBuild {}
foreach {p names} $ran {
    if {[lindex $names 0] ne "build"} {lappend noBuild $p}
    lappend all {*}[lmap n $names {if {$n eq "build"} continue; set n}]
}
check "parts: each one builds first, but not the ones with their own programs" $noBuild {unit}
check "parts: together each check of a deep file, one time" [lsort $all] [lsort [lrange $deepChecks 1 end]]
lassign [land -publish $h] rc out
check "parts: all passed, it lands" [list $rc [mainSha]] [list 0 $tip]

# A quiet file: the other parts have nothing to do, and it lands.
reset
set tip [branch land/y-quiet [list docs/dev/parts.md "# parts\n"]]
set h [file join $tmp h-parts-quiet]
set ran {}
foreach p $parts {
    lassign [land -full -watch -once -handoff $h -part $p] rc out
    lappend ran {*}[lindex [runs $out] 0 1]
}
check "parts, quiet: only main and unit have checks" $ran {build repo bloat unit}
lassign [land -publish $h] rc out
check "parts, quiet: it lands" [mainSha] $tip

# A job that dies gives no handoff: its checks have no result.
reset
set base [mainSha]
set tip [branch land/y-lost [list build.zig "// lost\n"]]
set h [file join $tmp h-parts-lost]
runParts $h [lsearch -all -inline -not $parts site]
lassign [land -publish $h] rc out
check "parts, one lost: it does not land" [mainSha] $base
check "parts, one lost: the words" [has $out "no result of the part site"] 1
check "parts, one lost: the branch waits, not failed" [list [heads] [failedList]] {y-lost {}}
runParts $h site
lassign [land -publish $h] rc out
check "parts, the lost one back: it lands" [mainSha] $tip

# Two parts fail: one refusal with both checks.
reset
set base [mainSha]
set tip [branch land/y-bad [list build.zig "// bad parts\n"]]
greenOnMain {unit web}
set h [file join $tmp h-parts-bad]
set env(ZTK_LAND_FAKE_FAIL) {unit web}
runParts $h $parts
unset env(ZTK_LAND_FAKE_FAIL)
file delete $tmp/gh.log
lassign [land -publish $h] rc out
check "parts, two bad: it does not land" [mainSha] $base
check "parts, two bad: the words name both" [has $out "(unit, web)"] 1
check "parts, two bad: one comment" [ghCount {/comments}] 1
check "parts, two bad: in the file failed one time" [failedList] $tip

# The parts of a run that saw two states of main do not make one result.
reset
set tip [branch land/y-odd [list build.zig "// odd\n"]]
set h [file join $tmp h-parts-odd]
runParts $h $parts
set base [mainSha]
set f [file join $h y-odd.web.land]
wfile $f [string map [list $base [string repeat a 40]] [readFile $f]]
lassign [land -publish $h] rc out
check "parts, two mains: it does not land" [list [mainSha] [heads]] [list $base y-odd]
check "parts, two mains: the words" [has $out "checked different trees"] 1

# Two parts that saw different tips land nothing.
reset
set tip [branch land/y-tips [list build.zig "// tips\n"]]
set h [file join $tmp h-parts-tips]
runParts $h $parts
set f [file join $h y-tips.web.land]
wfile $f [string map [list $tip [string repeat b 40]] [readFile $f]]
lassign [land -publish $h] rc out
check "parts, two tips: it does not land" [list [mainSha] [heads] [has $out "checked different tips"]] [list $base y-tips 1]

# A file with no form of a result counts as a part that is missing.
wfile $f "web {landed x}"
lassign [land -publish $h] rc out
check "parts, a broken file: it does not land" [list $rc [mainSha] [has $out "y-tips.web.land: not a result"] [has $out "no result of the part web"]] [list 0 $base 1 1]

# A check runs the code of its branch, so a branch can write a file that has
# the form of a refusal, but no commit. It must not stop the other branches.
wfile $f "web {refused {ref land/y-tips} {rows {}} {} x}"
lassign [land -publish $h] rc out
check "parts, a file with no commit: the publish goes on" [list $rc [mainSha] [has $out "y-tips.web.land: not a result"] [has $out "no result of the part web"]] [list 0 $base 1 1]

# The publish job makes the list of the checks itself: parts that all say
# passed, with no row of a check, do not land.
reset
set tip [branch land/y-short [list build.zig "// short\n"]]
set h [file join $tmp h-parts-short]
runParts $h $parts
set f [file join $h y-short.site.land]
wfile $f [string map {"{site ok 0 {}}" ""} [readFile $f]]
check "parts, a check with no row: the file has none" [has [readFile $f] "site ok"] 0
lassign [land -publish $h] rc out
check "parts, a check with no row: it does not land" [list [mainSha] [has $out "no result of site"]] [list $base 1]

# Each part has a new empty cache, also when the job names a kept one. In a
# kept cache zig takes the old result of the unit tests and runs none.
reset
set tip [branch land/y-cache [list docs/dev/cache.md "# cache\n"]]
set kept [file join $tmp kept-cache]
wfile $kept/o/old "old\n"
set script "set argv0 none; set argv {}; source [list $landTcl]
proc land::many {refs o} {puts \"cache: \[cacheDir\] \$::env(ZIG_LOCAL_CACHE_DIR) \[file exists \[cacheDir\]\]\"}
land::main {-watch -once -handoff [file join $tmp h-cache] -only full -part main}"
set save $env(ZTK_ZIG_CACHE)
set env(ZTK_ZIG_CACHE) $kept
set env(ZIG_LOCAL_CACHE_DIR) $kept
set out [exec tclsh << $script]
set env(ZTK_ZIG_CACHE) $save
unset env(ZIG_LOCAL_CACHE_DIR)
regexp {cache: (\S+) (\S+) (\d)} $out - a b there
check "parts: a new empty cache for zig" [list [expr {$a eq $b}] [expr {$a ne $kept}] $there] {1 1 0}
check "parts: the kept cache stays" [file exists $kept/o/old] 1

check "parts: a name of no part" [lindex [land -watch -once -handoff $h -only full -part none] 0] 1
check "parts: no -part with no -handoff" [has [lindex [land -watch -once -only full -part web] 1] "-part needs -handoff"] 1

# The workflow runs each part of the table, and no part stops another.
check "workflow: the parts of the lander" [split [string map {" " ""} [lindex [regexp -inline -line {^        part: \[(.*)\]$} $yml] 1]] ,] $parts
check "workflow: a failed part stops no other" [regexp -line {^      fail-fast: false$} $yml] 1
check "workflow: each part has -part" [regexp -line {land\.tcl .*-only full .*-part \$\{\{ matrix\.part \}\}$} $yml] 1
check "workflow: each part has its handoff" [list [regexp -line {^ +name: land-handoff-full-\$\{\{ matrix\.part \}\}$} $yml] [regexp -line {^ +pattern: land-handoff-full-\*$} $yml] [regexp -line {^ +merge-multiple: true$} $yml]] {1 1 1}
check "workflow: each part has a runner of GitHub" [regexp {\n  check-full:.*?\n    runs-on: ubuntu-latest\n} $yml] 1
check "workflow: the name that fullInFlight looks for" [regexp -line {^    name: Check .*\(a full run\)$} $yml] 1

file delete -force $tmp
puts "land-workflow: $passes passed, $fails failed"
exit [expr {$fails > 0}]
