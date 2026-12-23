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

# No lines of main for the check: no new line.
check "no lines of main" [land::newFails $dir B [file join $dir more.log] $wt site] {}

# The branches of a pass of -watch and -once: oldest first, with no
# failed commit and no empty name.
check "todo" [land::todo "a 111\nb 222\nc 333\n" {222}] {a c}
check "todo none" [land::todo "" {}] {}

# The handoff of a check job is no proof: a stack lands only when each
# commit has the patch of a commit of its branches.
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
g checkout -q $base
write repo/m.txt "m\n"; g add m.txt; g commit -qm "main moved"
set main [g rev-parse HEAD]
g cherry-pick $topic
set good [g rev-parse HEAD]
write repo/evil.txt "x\n"; g add evil.txt; g commit -qm "not in the branch"
set evil [g rev-parse HEAD]
set saved $::land::root
set ::land::root $repo
set item [dict create commit $topic branch topic ref land/topic]
check "stack of the branch" [land::checkStack [list $item] $main $good] 1
check "stack with a commit of no branch" [land::checkStack [list $item] $main $evil] 0
set ::land::root $saved

file delete -force $dir
if {$bad} {exit 1}
puts "land-fails: ok"
