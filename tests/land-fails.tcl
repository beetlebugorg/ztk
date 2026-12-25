# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Checks the failure lines of the lander (tools/land.tcl): a check that
# fails on main too stops a branch that adds a failure line, and lets a
# branch with the same lines through when only the times, the temp
# folders, the hashes, and the worktree differ.
#
#   tclsh tests/land-fails.tcl
set root [file dirname [file dirname [file normalize [info script]]]]
source [file join $root tools land.tcl]

set bad 0
proc check {what got want} {
    if {$got ne $want} {
        puts "FAIL: $what: got {$got}, want {$want}"
        incr ::bad
    }
}

set dir [file join [pwd] [format land-fails-%d [pid]]]
file delete -force $dir
file mkdir $dir
proc write {name text} {
    set f [open [file join $::dir $name] w]
    puts -nonewline $f $text
    close $f
}

check steady [land::steady {FAIL: /tmp/tmp.Ab12/smoke.png differ: char 36 in 12 s}] {FAIL: /tmp/X/smoke.png differ: char 36 in T}
check "steady thread" [land::steady {thread 14440 panic: index out of bounds at 0x1eb0431}] {thread N panic: index out of bounds at A}

# Main fails the check cli with one line.
set main /w/ztk-land-main-77
write main.log "ok: a\nFAIL: /tmp/tmp.X1/smoke.png $main/tests/golden/smoke.png differ: char 36\n91 rows\n"
write main-B.cli.fail [join [land::failLines [file join $dir main.log] $main] \n]

# The branch has the same failure in other folders: no new line.
set wt /w/ztk-land
write same.log "ok: a\nFAIL: /tmp/tmp.Q9/smoke.png $wt/tests/golden/smoke.png differ: char 36\n90 rows\n"
check "same failure" [land::newFails $dir B [file join $dir same.log] $wt cli] {}

# The branch adds a failure: the new line.
write more.log "FAIL: /tmp/tmp.Q9/smoke.png $wt/tests/golden/smoke.png differ: char 36\nthread 9 panic: index out of bounds: index 40, len 40\n"
check "new failure" [land::newFails $dir B [file join $dir more.log] $wt cli] {{thread N panic: index out of bounds: index 40, len 40}}

# The counts of zig build differ when the branch adds a test: no new
# line. The name of a failed test is one.
write counts.log "Build Summary: 64/66 steps succeeded (1 failed); 2237/2264 tests passed (25 skipped, 2 failed)\n+- run test 276 pass, 28 skip, 1 failed (305 total)\ntest transitive failure\nerror: the following build command failed with exit code 1:\nfailed command: ./.zig-cache/o/H/test --seed=0x1\nFAIL: /tmp/tmp.Q9/smoke.png $wt/tests/golden/smoke.png differ: char 36\n"
check "counts of the build: no new line" [land::newFails $dir B [file join $dir counts.log] $wt cli] {}
write named.log "Build Summary: 64/66 steps succeeded (1 failed)\nerror: 'tests.dialogs.test.a file dialog' failed:\n"
check "a failed test: a new line" [land::newFails $dir B [file join $dir named.log] $wt cli] {{error: 'tests.dialogs.test.a file dialog' failed:}}

# No lines of main for the check: no new line.
check "no lines of main" [land::newFails $dir B [file join $dir more.log] $wt site] {}

# A quiet file selects no area, also after a run set the flag quiet.
foreach flag {0 1} {
    set ::land::quiet $flag
    check "quiet file, flag $flag" [land::areasOf AGENTS.md] {}
}
set ::land::quiet 0

# The branches of a pass of -watch and -once: oldest first, with no
# failed commit and no empty name.
check "todo" [land::todo "a 111\nb 222\nc 333\n" {222}] {a c}
check "todo none" [land::todo "" {}] {}

# The handoff of a check job is no proof: the publish job believes
# only names and hashes of their form, at the tips of its own fetch.
set repo [file join $dir repo]
file mkdir $repo
proc g {args} { exec git -C $::repo {*}$args 2>@1 }
g init -q
g config user.name T; g config user.email t@example.com
write repo/a.txt "a\n"; g add a.txt; g commit -qm base
set base [g rev-parse HEAD]
g checkout -qb topic
write repo/b.txt "b\n"; g add b.txt; g commit -qm "add b"
set topic [g rev-parse HEAD]
write repo/evil.txt "x\n"; g add evil.txt; g commit -qm "zig fmt"
set evil [g rev-parse HEAD]
g update-ref refs/remotes/origin/land/topic $topic
set saved $::land::root
set ::land::root $repo
proc item {c b} { dict create commit $c branch $b ref $b }
check "trusted" [land::trusted [list [item $topic land/topic]] $base] ""
check "a commit that is not the tip" [land::trusted [list [item $evil land/topic]] $base] "land/topic is not at [string range $evil 0 9] on origin"
check "a branch of no form" [land::trusted [list [item $topic {land/x;rm}]] $base] "a branch with no form of land/NAME"
check "a branch with .." [land::trusted [list [item $topic land/../main]] $base] "a branch with no form of land/NAME"
check "a hash of no form" [land::trusted [list [item HEAD land/topic]] $base] "a commit with no form of a hash"
check "a base of no form" [land::trusted [list [item $topic land/topic]] main] "a base with no form of a hash"

# -publish makes the branch again from the tips of origin, and pushes it
# only when its tree is the checked tree.
set bare [file join $dir origin.git]
exec git init -q --bare $bare
g remote add origin $bare
g push -q origin $base:refs/heads/main $topic:refs/heads/land/topic
g fetch -q origin
set ::env(DEV_WORKTREES) [file join $dir wt]
file mkdir $::env(DEV_WORKTREES)
set good [exec git -C $repo rev-parse $topic^{tree}]
proc handoff {name tree} {
    set h [file join $::dir $name]
    file mkdir $h
    set res [dict create base $::base tree $tree rows {} onMain {} unknown {} sha ""]
    write $name/events [list [list landed [list [item $::topic land/topic]] $res build 1]]
    return $h
}
# Quiet: a refusal here writes no comment on GitHub. With ZTK_LAND_FAKE and a
# folder as origin, the lander fast-forwards main in that folder, in place of
# a push to GitHub.
set ::land::quiet 1
set ::env(ZTK_LAND_FAKE) 1
set ::env(ZTK_LAND_FAKE_UNSIGNED) [list "add b"]
land::publish [handoff h0 $good]
check "a commit with no valid signature: no push" [exec git -C $bare rev-parse main] $base
unset ::env(ZTK_LAND_FAKE_UNSIGNED)
g fetch -q origin
# No answer of GitHub is no refusal: the branch waits for the next pass. A tip
# that does not fast-forward is one, so that the author hears of it.
set ::refusals {}
rename land::refused land::refusedReal
proc land::refused {item res why} {lappend ::refusals $why}
rename land::unsigned land::unsignedReal
proc land::unsigned {base commit} {return -code error -errorcode {LAND ASK} "GitHub gives no answer"}
land::publish [handoff h0a $good]
check "no answer of GitHub: no push" [exec git -C $bare rev-parse main] $base
check "no answer of GitHub: no refusal" $::refusals {}
rename land::unsigned {}; rename land::unsignedReal land::unsigned
rename land::forward land::forwardReal
proc land::forward {wt items base} {return -code error -errorcode {LAND FORWARD} "the tip does not fast-forward onto main"}
g fetch -q origin
land::publish [handoff h0b $good]
check "a tip that does not fast-forward: no push" [exec git -C $bare rev-parse main] $base
check "a tip that does not fast-forward: a refusal" $::refusals {{the tip does not fast-forward onto main}}
rename land::forward {}; rename land::forwardReal land::forward
rename land::refused {}; rename land::refusedReal land::refused
# The stand-in of the tests works only with a folder as origin.
g remote set-url origin https://github.com/none/none.git
check "no stand-in in a real land" [land::standIn] 0
g remote set-url origin $bare
check "the stand-in of the tests" [land::standIn] 1
# A file that a tool can repair: the lander names the check, and makes no commit.
set fixers $::land::fixers
set ::land::fixers {fmt {"Format" "echo more >> b.txt"}}
g checkout -q --detach $topic
set was [g rev-parse HEAD]
check "a fixer is named" [land::autoFix $repo $base fmt] fmt
check "a fixer leaves no commit and no change" [list [g rev-parse HEAD] [g status --porcelain --untracked-files=no]] [list $was {}]
set ::land::fixers $fixers
g fetch -q origin
land::publish [handoff h1 0123456789012345678901234567890123456789]
check "a tree that differs: no push" [exec git -C $bare rev-parse main] $base
g fetch -q origin
land::publish [handoff h2 $good]
check "the checked tree: the push" [exec git -C $bare rev-parse main^{tree}] $good
check "the commit stays as its author made it" [exec git -C $bare rev-parse main] $topic
check "the branch is gone" [catch {exec git -C $bare rev-parse -q --verify land/topic}] 1

# A tip of tools/land-hold.txt of origin/main does not land; a new tip
# of the same name does.
file mkdir [file join $repo tools]
write repo/tools/land-hold.txt "# held\n$topic land/topic\n"
g checkout -q -B main $base
g add tools/land-hold.txt; g commit -qm hold
g push -q -f origin main
g fetch -q origin
check "held" [land::held] [list $topic]
check "held tip: no land" [land::todo "land/topic $topic" [land::held]] {}
check "held tip: no push" [land::trusted [list [item $topic land/topic]] $base] "land/topic is held at [string range $topic 0 9] (tools/land-hold.txt)"
check "new tip: lands" [land::todo "land/topic $evil" [land::held]] {land/topic}

# A refused tip of a branch land/* waits for its author: -waiting names it
# with its newest reason, and not a held tip or a tip that is on main.
set state [file join [land::gitdir] ztk-land]
file mkdir $state
g checkout -q -B w1 main
write repo/w1.txt "w1\n"
g add w1.txt; g commit -qm w1
set w1 [g rev-parse HEAD]
g checkout -q main
g push -q -f origin w1:refs/heads/land/w1 $topic:refs/heads/land/topic $base:refs/heads/land/old
g fetch -q origin
set f [open [file join $state failed] a]; puts $f $w1; puts $f $topic; puts $f $base; close $f
set f [open [file join $state why] a]; puts $f "$w1 the old reason"; puts $f "$w1 bring land/w1 onto the newest main"; close $f
check "waiting: the refused tip, with its newest reason" [land::waiting] [list [list land/w1 $w1 "bring land/w1 onto the newest main"]]
g push -q origin :refs/heads/land/w1 :refs/heads/land/topic :refs/heads/land/old
g fetch -q --prune origin
check "waiting: none" [land::waiting] {}
file delete [file join $state failed] [file join $state why]

# A branch whose commits are on main in another form leaves no commit
# in a merge: it is refused as empty, with no check.
g cherry-pick $topic
g push -q origin main
set wt2 [file join $dir wt2]
check "on main in another form: empty" [list [catch {land::prepare $wt2 [list [item $topic land/topic]]} m o] [expr {[dict exists $o -errorcode] ? [lrange [dict get $o -errorcode] 0 1] : ""}]] {1 {LAND 0}}
check "empty by an earlier branch of the stack: no error" [catch {land::prepare $wt2 [list [item $evil land/topic] [item $topic land/topic]]}] 0
check "one commit left: no error" [catch {land::prepare $wt2 [list [item $evil land/topic]]}] 0
catch {g worktree remove --force $wt2}

# A full run that passed while main moved: the next pass takes the fast
# path for its tip, until main changes the files of the branch again.
g checkout -q -b big $base
write repo/c.txt "c\n"; g add c.txt; g commit -qm "add c"
set big [g rev-parse HEAD]
g checkout -q main
write repo/c.txt "main c\n"; g add c.txt; g commit -qm "c on main"
g push -q origin main; g fetch -q origin
set m1 [g rev-parse origin/main]
check "fast: main changed its file" [land::fast [item $big land/big] $m1] 0
land::rememberPass [list [item $big land/big]] $m1
check "fast: passed on this main" [land::fast [item $big land/big] $m1] 1
write repo/d.txt "d\n"; g add d.txt; g commit -qm "d on main"
g push -q origin main; g fetch -q origin
check "fast: main moved, not on its file" [land::fast [item $big land/big] [g rev-parse origin/main]] 1
write repo/c.txt "main c 2\n"; g add c.txt; g commit -qm "c again"
g push -q origin main; g fetch -q origin
check "fast: main changed its file again" [land::fast [item $big land/big] [g rev-parse origin/main]] 0
check "passed: another tip" [land::passedBase $topic] ""

# The fast path lands one branch at a time now (ztk#2568): a single branch
# passes the compile check and is handed to the publish job, a stack of
# several is refused with the rule, and a branch that fails the compile
# check is refused alone. The build check is faked.
proc fastBranch {name file} {
    g checkout -q -B $name origin/main
    write repo/$file "$file\n"; g add $file; g commit -qm "add $file"
    g push -q -f origin $name:refs/heads/land/$name
    g fetch -q origin
    item [g rev-parse HEAD] land/$name
}
set f1 [fastBranch f1 f1.txt]
set f2 [fastBranch f2 f2.txt]
set f3 [fastBranch f3 f3.txt]
set savedChecks $::land::checks
set ::land::checks [dict create build {{} {true}}]
set fo [dict create dry 0 keep 0 tries 1 wrap "" tksuite 0 full 0 only "" limit 0]
set ::env(ZTK_ZIG_CACHE) [file join $dir cache]
set ::land::handoff [file join $dir hf]
set ::land::events {}
set ::land::stop 0
land::stack [list $f1] $fo build
check "fast: one branch is handed on" [lmap e $::land::events {list [lindex $e 0] [llength [lindex $e 1]] [lindex $e 3]}] {{landed 1 build}}
set ::land::events {}
set ::land::stop 0
land::stack [list $f1 $f2 $f3] $fo build
check "fast: a stack is refused by the rule" [lmap e $::land::events {
    if {[lindex $e 0] eq "refused"} {list refused [dict get [lindex $e 1] ref] [string match {*one branch at a time*} [lindex $e 3]]} else {list landed}
}] {{refused land/f1 1}}
set bad1 [fastBranch b1 bad.txt]
set ::env(ZTK_LAND_FAKE_FAIL) build
set ::land::events {}
set ::land::stop 0
land::stack [list $bad1] $fo build
check "fast: a failed compile is refused alone" [lmap e $::land::events {
    if {[lindex $e 0] eq "refused"} {list refused [dict get [lindex $e 1] ref] [lindex $e 3]} else {list landed}
}] {{refused land/b1 {the compile check failed}}}
unset ::env(ZTK_LAND_FAKE_FAIL)
set ::land::checks $savedChecks
set ::land::handoff ""
set ::land::stop 0
unset ::env(ZTK_ZIG_CACHE)

# A refused branch that names no issue gets the reason on its tip commit.
set ::ghcalls {}
proc land::exec {args} {
    if {[lindex $args 0] eq "gh"} {lappend ::ghcalls [lrange $args 0 2]; return ""}
    uplevel 1 [list ::exec {*}$args]
}
set ::land::quiet 0
land::refused [item $topic land/topic] [dict create rows {} onMain {}] "a conflict"
check "no issue: a comment on the commit" $::ghcalls [list [list gh api "repos/{owner}/{repo}/commits/$topic/comments"]]
rename land::exec {}
set ::land::root $saved

# A failed check that passes on main and has no fixer stops the run: the
# checks after it do not run. A check that fails on main runs to the end.
set savedChecks $::land::checks
set ::land::checks [dict create a {{} {true}} b {{} {false}} c {{} {true}}]
file mkdir [file join $dir logs]
set ::env(ZTK_LAND_FAKE_FAIL) b
set rows [land::runChecks $dir {a b c} "" [file join $dir logs] {b}]
check "stop: the checks after a check ok on main" [lmap r $rows {lrange $r 0 1}] {{a ok} {b fail}}
set rows [land::runChecks $dir {a b c} "" [file join $dir logs] {}]
check "stop: no stop when main fails it" [lmap r $rows {lrange $r 0 1}] {{a ok} {b fail} {c ok}}
unset ::env(ZTK_LAND_FAKE_FAIL)
set ::land::checks $savedChecks
write main-B9.tsv "build ok\nfmt ok\nunit fail\nrepo ok\n"
set fx [dict keys $::land::fixers]
check "okOnMain: ok and no fixer" [lsort [land::okOnMain $dir B9]] [lsort [lmap n {build fmt repo} {if {$n in $fx} continue; set n}]]
check "okOnMain: no file" [land::okOnMain $dir NONE] {}

# A full run past its limit starts no next check.
set ::land::checks [dict create a {{} {true}} b {{} {true}}]
set ::land::deadline [expr {[clock seconds] - 1}]
set rows [land::runChecks $dir {a b} "" [file join $dir logs]]
check "limit: no check after the limit" [lmap r $rows {lrange $r 0 1}] {{a limit}}
set ::land::deadline 0
set rows [land::runChecks $dir {a b} "" [file join $dir logs]]
check "limit: none" [lmap r $rows {lrange $r 0 1}] {{a ok} {b ok}}
set ::land::checks $savedChecks

# A Zig cache with a manifest of an output that went: the check fails
# while h/ has the manifest, and the lander empties h/ once and runs it
# again. A check that fails for another reason runs once.
set zc [file join $dir zc]
file mkdir [file join $zc h] [file join $zc o]
write zc/h/stale.txt "0 1 2 abc options.zig\n"
set saidEnv [expr {[info exists ::env(ZIG_LOCAL_CACHE_DIR)] ? $::env(ZIG_LOCAL_CACHE_DIR) : ""}]
set saidFake $::env(ZTK_LAND_FAKE)
unset ::env(ZTK_LAND_FAKE)
set ::env(ZIG_LOCAL_CACHE_DIR) $zc
# The commands are scripts: exec of Tcl on Windows breaks up the quotes of a
# command apart.
write stale.sh "echo x >> count\nif test -f zc/h/stale.txt; then echo 'error: unable to load options.zig: FileNotFound'; exit 1; fi\n"
write real.sh "echo x >> count.real\necho 'error: expected type bool, found u8'\nexit 1\n"
set ::land::checks [dict create stale {{} {sh stale.sh}} real {{} {sh real.sh}}]
set rows [land::runChecks $dir {stale real} "" [file join $dir logs]]
proc runs {name} {set ch [open [file join $::dir $name]]; set n [llength [split [string trim [read $ch]] \n]]; close $ch; return $n}
check "cache: the check passes on the second run" [lmap r $rows {lrange $r 0 1}] {{stale ok} {real fail}}
check "cache: two runs of the check with the fault, one of the other" [list [runs count] [runs count.real]] {2 1}
check "cache: the manifests are gone, h/ stays" [list [glob -nocomplain -directory [file join $zc h] *] [file isdirectory [file join $zc h]]] {{} 1}
check "cacheFault: the forms of the fault" [lmap t {
    "error: unable to load options.zig: FileNotFound"
    "error: FileNotFound: CACHE/o/0123456789abcdef0123456789abcdef/options.zig"
    "error: checking cache failed: FileNotFound"
    "error: expected type bool, found u8"
} {write f.log $t; expr {[land::cacheFault [file join $dir f.log]] ne ""}}] {1 1 1 0}
if {$saidEnv eq ""} {unset ::env(ZIG_LOCAL_CACHE_DIR)} else {set ::env(ZIG_LOCAL_CACHE_DIR) $saidEnv}
set ::env(ZTK_LAND_FAKE) $saidFake
set ::land::checks $savedChecks

# A prune deletes the oldest outputs and all of the manifests, and when it
# stops on the way it leaves no manifest: h/ goes before o/.
set zc [file join $dir zp]
foreach {d age} {a 300 b 200 c 100} {
    file mkdir [file join $zc o $d]
    write zp/o/$d/big [string repeat x 400000]
    file mtime [file join $zc o $d] [expr {[clock seconds] - $age}]
}
file mkdir [file join $zc h]
write zp/h/m.txt manifest
rename file land::realFile
proc file {args} {
    if {[lindex $args 0] eq "delete" && [string match */o/* [lindex $args end]]} {
        set ::hAtDelete [glob -nocomplain -directory [file join $::zc h] *]
    }
    land::realFile {*}$args
}
set ::hAtDelete none
land::prune $zc 0
rename file {}
rename land::realFile file
check "prune: no manifest while an output goes" $::hAtDelete {}
check "prune: the oldest outputs go, h/ stays and is empty" [list [lmap d [glob -nocomplain -directory [file join $zc o] *] {file tail $d}] [glob -nocomplain -directory [file join $zc h] *] [file isdirectory [file join $zc h]]] {c {} 1}

# An emptying of h/ that stopped between its rename and its delete left
# h.old-PID of a process that is gone. The next emptying deletes it.
set gone 999999
while {[land::alive $gone]} {incr gone}
file mkdir [file join $zc h.old-$gone x]
land::emptyManifests $zc
check "emptyManifests: the old h/ of one that stopped goes" [glob -nocomplain -tails -directory $zc h.old-*] {}

# The full run of a pass: each branch, and none with -only fast. A job of
# a workflow (-handoff) stops after the first branch that had a check: a
# branch refused before its checks (land::landable) lets the next one go.
set o [dict create only "" limit 0]
set ::land::handoff ""
check "pickFull: a stack on a host" [land::pickFull {x y z} $o] {x y z}
set ::land::handoff /tmp/h
check "pickFull: each branch in a job too" [land::pickFull {x y z} $o] {x y z}
check "pickFull: none with -only fast" [land::pickFull {x y z} [dict replace $o only fast]] {}
rename land::stack land::realStack
proc land::stack {items o {mode full}} {
    lappend ::stacked [lindex $items 0]
    if {[lindex $items 0] in $::refusedEarly} {set ::land::early 1}
}
set ::land::stop 0
set ::stacked {}; set ::refusedEarly {x}
land::fullRun {x y z} $o
check "fullRun: in a job, a refusal before the checks lets the next branch go" $::stacked {x y}
set ::stacked {}; set ::refusedEarly {}
land::fullRun {x y z} $o
check "fullRun: in a job, the first branch with a check ends the pass" $::stacked {x}
set ::land::handoff ""
set ::stacked {}
land::fullRun {x y z} $o
check "fullRun: on a host, each branch" $::stacked {x y z}
rename land::stack {}
rename land::realStack land::stack

file delete -force $dir
if {$bad} {exit 1}
puts "land-fails: ok"
