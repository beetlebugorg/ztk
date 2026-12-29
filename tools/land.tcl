# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Whoever makes this file load, run, or believe a file that is new to it
# adds that file to the list of the door of the hub first
# (server/locked.tcl there), and then to lockGlobs below.
#
# The only way to main of ztk (AGENTS.md). It checks a branch on the
# newest main, and pushes it to main only when each check passes. There
# are no pull requests. It runs in tclsh 8.6 or later, and in ztcl.
#
#   tclsh tools/land.tcl fix-x           land a local branch or commit
#   tclsh tools/land.tcl land/fix-x      land a pushed branch land/NAME
#   tclsh tools/land.tcl -watch          land each pushed branch land/NAME
#   tclsh tools/land.tcl -watch -once    one pass of -watch, then end (CI)
#   tclsh tools/land.tcl -watch -once -handoff DIR   the pass of a job with
#                                        no rights: no push, no comment
#   tclsh tools/land.tcl -publish DIR    push and comment what DIR hands on
#   tclsh tools/land.tcl -waiting        the branches land/NAME that wait
#                                        for their authors; exit code 1
#                                        when there is one
#   ... -only fast|full                  only the branches of the fast path,
#                                        or only those of a full run
#   ... -limit MIN                       a full run that passes MIN minutes
#                                        fails before its next check
#   ... -part NAME                       with -handoff: a full run does only
#                                        its build and the checks of the
#                                        part NAME (the table parts below)
#
# With -handoff a full run takes one branch, never a stack. The workflow
# Land runs the fast and the full branches in two jobs, so a full run of
# an hour holds no branch of the fast path. It runs the parts of a full
# run in jobs at the same time, each on its own machine: a compile of ztk
# needs 7 GB, so one machine of 16 GB has no room for more of them.
# Each part writes DIR/NAME.PART.land. -publish DIR puts the parts of a
# branch together (land::results): the branch lands only when each part
# passed for the same tip, main, and tree. A part that is missing lands
# nothing. The publish job also makes the list of the checks of the branch
# itself, and pushes only when the parts have a result for each of them.
# -publish lands no branch that changes the guard of the lander
# (lockGlobs): `.github/`, tools/land.tcl, and the rest of the list of
# the door of the hub. Such a change moves the power of the lander, and
# lands only by hand. A merge of the branch lists the commits that it merges,
# or the branch does not land (land::unlisted).
# A part builds in a new empty Zig cache: in a kept one, zig takes the
# result of an earlier run of the unit tests and runs no test.
#   tclsh tools/land.tcl fix-x -dry      check only: no push, no comment
#   tclsh tools/land.tcl fix-x -tksuite  also run the Tk suite (about 15 min)
#
# A branch land/NAME has a fast path: the session that pushes it runs the
# tests first. When its base is main, or when main did not change its
# files since its base, it lands after a compile check only (zig build).
# The other refs land as one stack with the checks of their areas, and a
# failed stack splits in two halves (a bisection). -watch checks main in
# the background after the lands (-main FROM): a red main writes
# GITDIR/ztk-land/red, and -watch lands nothing until main passes again.
#   tclsh tools/land.tcl -why FILE       the areas of a file, and the checks
#
# Options: -wrap CMD runs each check under CMD, such as a slot for
# builds. -tries N is the most runs of the checks when main moves
# (default 3). -keep keeps the worktree. -every S is the time between two
# looks of -watch (default 60).
#
# The steps of one land:
#
# 1. Take the lock of the repo: the file GITDIR/ztk-land/lock, where
#    GITDIR is the common git folder of each worktree. A second land on
#    the same machine waits. A lock of a process that is gone is stale.
# 2. Fetch main (and the branch land/NAME), and merge the branch into
#    origin/main in the temp worktree ztk-land of $DEV_WORKTREES, else of
#    /data/fx when the host has it, else beside the main checkout. A
#    conflict stops the land. No commit of the branch changes, so each
#    keeps the signature of its author.
# 3. Find the areas of the changed files (the table areas below), and
#    run the checks of each area, in the order of the table checks. The
#    build, the unit tests, check-repo, and bloat run always. The .zig-cache of
#    the worktree is a link to the shared cache of the repo,
#    ~/Projects/.cache/ztk-zig ($ZTK_ZIG_CACHE). The lander prunes it when
#    it has more than 30 GB.
# 4. A check that fails runs on main too, at the same commit. When each
#    failed check fails on main too, the land goes on, and the comment
#    names those checks. GITDIR/ztk-land/main-SHA.tsv keeps the states of
#    main, so a check runs at most once for each commit of main, and
#    main-SHA.CHECK.fail keeps the failure lines of each check that fails.
#    A branch whose log of the check has a failure line that main has not
#    fails the land: a break inside a check that is already broken does
#    not hide.
# 5. Fetch main again. When main moved during the checks, go back to
#    step 2 (at most -tries times). Then push to main with a fast-forward.
# 6. For each #N in the messages of the commits, comment on issue N:
#    "Landed in SHA, ships in MILESTONE", with the checks and their times.
#    "Closes #N" (or Fixes, Resolves) closes the issue. Delete the branch
#    land/NAME.
#
# A failed land comments on each issue with the failed checks, keeps the
# branch, and records the commit in GITDIR/ztk-land/failed, so -watch does
# not land the same commit again. -watch fetches the branches land/* of
# origin each minute and lands them, oldest first.
#
# The rules of the areas, in this order:
#
# 1. A deep file selects each area: the build, the workflows, this tool.
# 2. A quiet file selects no area: text for people and plans.
# 3. A file in the globs of an area selects that area.
# 4. A file in no glob selects each area, so a path that the table
#    forgets makes more checks run, never fewer.

namespace eval land {
    variable quiet 0
    # -handoff DIR: the folder of the handoff of a check job with no
    # rights. The job pushes nothing and comments on nothing: it writes
    # the events of its pass to DIR/events, and the first stack that
    # passes, and stops there. -publish DIR in a job
    # with rights pushes that stack and writes the comments.
    variable handoff ""
    variable events {}
    variable stop 0
    # 1 when the last attempt was refused before its first check
    # (land::landable): such a refusal does not end a pass.
    variable early 0
    # The end of a full run with -limit, in clock seconds, or 0.
    variable deadline 0
    variable root [file dirname [file dirname [file normalize [info script]]]]
    variable ztk zig-out/bin/ztk
    variable deep {build.zig build.zig.zon .github/workflows/** .github/actions/** tools/land.tcl}
    # The lock of the publish job: a change of these files changes the power
    # of the lander itself (a workflow, or the code that pushes with its
    # rights), so -publish never lands it. They land only by hand (ztk#2601).
    # The list is the one of the door of the hub (server/locked.tcl there):
    # also handoff/, the folder of the results that -publish reads, which
    # comes from main when a check job gave none, and zig-out/, .dev/, and
    # the files of ./dev, which ztk has none of today.
    variable lockGlobs {.github/** tools/land.tcl handoff/** zig-out/** .dev/** dev dev.cmd tools/dev.tcl tools/dev/**}
    # The paths of the quiet files. The flag quiet above is no list of
    # paths: a run sets it to 0 or 1.
    variable quietPaths {
        LICENSE licenses/** .github/ISSUE_TEMPLATE/**
        docs/dev/** ci/** bench/** skills/** tools/release-* tools/modmap.* .gitignore
        .gitattributes AGENTS.md PROCESS.md WRITING.md ISSUES.md
    }
    # The files of the quiet paths that a check reads.
    variable loud {docs/dev/tksuite-*.tsv}
    # area -> {globs checks ?skip?}. The checks of an area run when a
    # changed file is in its globs and not in its skip globs.
    variable areas {
        core {
            {src/** tests/** tools/*.zig tools/*.sh tools/*.py tools/*.tcl examples/** assets/**}
            {cli cli-doc refcheck commands samples api-index api-parity debug}
        }
        docs {
            {docs/** *.md changes/** examples/** assets/** tools/site* tools/ref* tools/check-commands.tcl
             tools/doc-style.py tools/pictures.py tools/samples.tcl tools/api-index.tcl}
            {cli-doc refcheck commands samples api-index site}
            {docs/dev/**}
        }
        bindings {
            {bindings/** src/api/** src/api.zig src/libztk.zig src/libztk_tk.zig tools/api-gen/** tools/api-parity*}
            {api-parity bindings}
        }
        web {
            {web/** npm/** tests/web* tests/browser*.mjs tools/web* tools/wasm* src/platform/** src/web.zig src/web_ext_none.zig examples/web-extension/**}
            {web}
        }
        buckets {
            {tools/tksuite* tools/tktest.tcl docs/dev/tksuite-*.tsv}
            {buckets}
        }
        ztcl-package {
            {build.zig build.zig.zon tools/ztcl-package.tcl}
            {ztcl-package}
        }
        theme-contrast {
            {src/themes/*.css docs/site/ember.css tools/guide/*.tcl tools/theme-contrast.tcl}
            {theme-contrast}
        }
        package-paths {
            {build.zig build.zig.zon tools/package-paths.tcl}
            {package-paths}
        }
        lander {
            {tools/land.tcl tools/test/land-workflow.tcl .github/workflows/land.yml}
            {lander}
        }
    }
    # name -> {needs command}, in the order of a run. A command is a line
    # of sh in the root of the worktree. A check whose needs are not on
    # the PATH skips, and the comment names it.
    # The check unit is red when the tests pass and a test writes on
    # stderr: Zig names such a test with "failed command:", and the run looks
    # red. Other lines of zig build, such as "info: fetching", stay.
    # The check debug runs the examples of the debugging pages, which print
    # pixel counts and places of widgets: a change of the look, of a debug
    # command, or of an example changes them. It needs seconds.
    variable checks {
        build      {{} {zig build}}
        unit       {{} {e=$(mktemp); zig build test 2>"$e"; r=$?; cat "$e" >&2; if [ $r = 0 ] && grep -q "^failed command: " "$e"; then echo "land: the tests passed, and a test wrote on stderr"; r=1; fi; rm -f "$e"; exit $r}}
        repo       {{} {tclsh tools/check-repo.tcl && tclsh tools/changelog.tcl --self-test && tclsh tests/land-fails.tcl && tclsh tests/start.tcl}}
        bloat      {{} {tclsh tests/bloat.tcl && tclsh tools/bloat.tcl deps && tclsh tools/bloat.tcl libs zig-out/bin/ztk && tclsh tools/bloat.tcl start debug zig-out/bin/ztk}}
        cli        {{} {sh tests/cli.sh && zig-out/bin/ztk --headless --allow exec,file,channels tests/cli-table.tcl}}
        cli-doc    {{} {sh tools/cli-doc.sh zig-out/bin/ztk > /dev/null}}
        refcheck   {{} {sh tools/ref-check.sh}}
        commands   {{} {zig-out/bin/ztk --headless --allow file,channels,exec tools/check-commands.tcl zig-out/bin/ztk}}
        samples    {{} {zig-out/bin/ztk --headless --allow exec,file,channels,event tools/samples.tcl -check}}
        api-index  {{} {sh tests/api-index.sh}}
        api-parity {{} {zig build bindings && zig-out/bin/ztk --headless --exit-after-frames 1 --allow file,channels,exec tools/api-parity.tcl check}}
        debug      {{} {sh tests/debug-examples.sh}}
        bindings   {{go cargo} {zig build bindings && zig build libztk && tclsh tests/kitpaths.tcl zig-out/lib && L=$PWD/zig-out/lib && (cd bindings/go && PKG_CONFIG_PATH=$L/pkgconfig go test ./...) && (cd bindings/rust && ZTK_LIB_DIR=$L cargo test -q) && zig build widget-examples && zig-out/bin/ztk --headless --allow file,channels,exec,env tools/widget-langs.tcl -strict}}
        web        {{node} {zig build wasm && zig-out/bin/ztk --headless --allow file,channels,exec tools/wasm-size.tcl check && sh tests/web-bundle.sh && sh tests/web-extension.sh && sh tests/wasm-split.sh && node tests/web-dom.mjs zig-out/web/ztk.js && node tests/web-field.mjs zig-out/web/ztk.js && node tests/web-platform.mjs zig-out/web/ztk.wasm && node tests/web-next.mjs zig-out/web/ztk.wasm && node tests/web-recursion.mjs zig-out/web/ztk.wasm && node tests/web-quiet.mjs && node tests/web-zoom.mjs zig-out/web/ztk.wasm}}
        ztcl-package {{} {zig build --fetch && tclsh tools/ztcl-package.tcl}}
        theme-contrast {{} {tclsh tools/theme-contrast.tcl && tclsh tools/guide/written.tcl}}
        package-paths {{} {tclsh tools/package-paths.tcl}}
        lander     {{} {tclsh tools/test/land-workflow.tcl}}
        buckets    {{} {tclsh tools/tksuite-bucket.tcl --self-test && tclsh tools/tksuite-bucket.tcl -o .land-open.tsv > /dev/null && diff docs/dev/tksuite-open.tsv .land-open.tsv; r=$?; rm -f .land-open.tsv; exit $r}}
        site       {{} {zig build wasm && rm -rf .land-site && SITE_GUIDE=optional zig-out/bin/ztk --headless --allow interp,exec,file,channels,event,package,clock tools/site.tcl .land-site && zig-out/bin/ztk --headless --allow file,channels,exec tools/site-check.tcl .land-site; r=$?; rm -rf .land-site; exit $r}}
        tksuite    {{} {[ -d .tk-src/core-8-6-16 ] || tclsh tools/fetch-tk.tcl; tclsh tools/tksuite.tcl -j 8 -o .land-files.tsv > /dev/null && tclsh tools/land.tcl -counts docs/dev/tksuite-files.tsv .land-files.tsv; r=$?; rm -f .land-files.tsv; exit $r}}
    }
    # The check of the speed of the renderer runs on main after each land,
    # in .github/workflows/main-check.yml: its ReleaseFast build is 767 s
    # from an empty cache, and the optimizer uses one core.
    # A check added here, or a change of the table above, also changes
    # what tools/test/land-workflow.tcl expects: run it before the push
    # (ztk#180, where the check lander failed a train).
    variable always {build unit repo bloat}
    # part -> its checks, for the jobs of a full run (-part). A check that
    # no part names is in the part main, so a new check runs before somebody
    # gives it a part. The publish job waits for each part by these names,
    # so a new part needs its name in the matrix of
    # .github/workflows/land.yml.
    variable parts {
        unit     {unit}
        bindings {bindings package-paths}
        web      {web}
        site     {site}
    }
    # The checks that make their own program and use nothing of the check
    # build. A part with only such checks leaves the build to the others.
    variable ownBuild {unit}
    # The build of a part that also needs the web build: one zig build makes
    # both programs at the same time.
    variable partBuild {web {zig build install wasm} site {zig build install wasm}}
    # The part of this run, or "" for each check.
    variable part ""
}

# The regular expression of a glob: * and ? stay in one folder, ** goes
# across folders, and **/ also matches no folder.
proc land::globRe {g} {
    set re ^
    for {set i 0} {$i < [string length $g]} {incr i} {
        set c [string index $g $i]
        if {[string range $g $i $i+2] eq "**/"} {append re {(?:.*/)?}; incr i 2
        } elseif {[string range $g $i $i+1] eq "**"} {append re {.*}; incr i
        } elseif {$c eq "*"} {append re {[^/]*}
        } elseif {$c eq "?"} {append re {[^/]}
        } elseif {[string is alnum $c]} {append re $c
        } else {append re \\$c}
    }
    return $re\$
}

proc land::matches {globs file} {
    foreach g $globs {if {[regexp -- [globRe $g] $file]} {return 1}}
    return 0
}

# The areas that one file selects, as a dict: area -> the reason.
proc land::areasOf {file} {
    variable deep
    variable quietPaths
    variable loud
    variable areas
    if {[matches $deep $file]} {return [dict map {a v} $areas {string cat "$file (deep)"}]}
    if {[matches $quietPaths $file] && ![matches $loud $file]} {return {}}
    set out [dict create]
    dict for {a v} $areas {
        if {[matches [lindex $v 0] $file] && ![matches [lindex $v 2] $file]} {dict set out $a $file}
    }
    if {[dict size $out] == 0} {return [dict map {a v} $areas {string cat "$file (in no area)"}]}
    return $out
}

# The checks of a list of changed files, in the order of the table.
proc land::plan {files tksuite} {
    variable areas
    variable checks
    variable always
    set want $always
    foreach f $files {
        dict for {a why} [areasOf $f] {lappend want {*}[lindex [dict get $areas $a] 1]}
    }
    if {$tksuite} {lappend want tksuite}
    lmap n [dict keys $checks] {if {$n ni $want} continue; set n}
}

# The names of the parts: main, then those of the table parts.
proc land::partNames {} {
    variable parts
    concat main [dict keys $parts]
}

# The part of the check NAME.
proc land::partOf {name} {
    variable parts
    dict for {p own} $parts {if {$name in $own} {return $p}}
    return main
}

# The checks NAMES of the part PART, in the same order, with the build
# first when one of them needs it. Empty when the part has none of them.
proc land::ofPart {names part} {
    set mine [lmap n $names {if {$n eq "build" || [partOf $n] ne $part} continue; set n}]
    variable ownBuild
    if {![llength [lmap n $mine {if {$n in $ownBuild} continue; set n}]]} {return $mine}
    concat build $mine
}

# Fails when the pass count of a file of the Tk suite in `got` is below
# the count of `base` (both in the format of tksuite.tcl -o).
proc land::counts {base gotfile} {
    set want [dict create]
    set got [dict create]
    foreach path [list $base $gotfile] key {want got} {
        set f [open $path]
        foreach line [split [read $f] \n] {
            if {$line eq "" || [string index $line 0] eq "#"} continue
            dict set $key [lindex [split $line \t] 0] [lindex [split $line \t] 2]
        }
        close $f
    }
    set bad 0
    dict for {file n} $want {
        set g [expr {[dict exists $got $file] ? [dict get $got $file] : 0}]
        if {$g < $n} {puts "FAIL $file: pass $g, recorded $n"; incr bad}
    }
    puts "tksuite: [dict size $got] files, $bad below the record"
    expr {$bad ? 1 : 0}
}

# A word for sh, in single quotes.
proc land::shq {word} {
    return '[string map {' '\''} $word]'
}

proc land::git {args} {
    variable root
    exec git -C $root {*}$args
}

proc land::alive {pid} {
    if {![string is integer -strict $pid]} {return 0}
    if {$::tcl_platform(platform) eq "windows"} {
        return [expr {![catch {exec tasklist /FI "PID eq $pid" /NH} out] && [string match "*$pid*" $out]}]
    }
    # A zombie (state Z) is a process that ended.
    if {![catch {open /proc/$pid/stat} ch]} {
        set st [read $ch]; close $ch
        if {[lindex [regexp -inline {\) (\S)} $st] 1] eq "Z"} {return 0}
    }
    expr {![catch {exec kill -0 $pid}]}
}

# Takes the lock of the repo, and waits while another land holds it.
proc land::lock {dir pr} {
    file mkdir $dir
    set lock [file join $dir lock]
    set said 0
    while {[catch {open $lock {WRONLY CREAT EXCL}} ch]} {
        set who ""
        catch {set f [open $lock]; set who [string trim [read $f]]; close $f}
        lassign $who pid host
        if {$host eq [info hostname] && ![alive $pid]} {
            puts "land: the lock of process $pid is stale: take it"
            file delete -force $lock
            continue
        }
        if {!$said} {puts "land: wait for the land that holds the lock: $who"; set said 1}
        after 15000
    }
    puts $ch "[pid] [info hostname] $pr [clock format [clock seconds] -format %H:%M:%S]"
    close $ch
    return $lock
}

# Makes the worktree at origin/main with the items merged into it, one
# after the other. These merges are only for the checks. No commit of a
# branch changes, so each keeps the signature of its author (Jeremy,
# 2026-12-23). Gives the commit of main.
proc land::prepare {wt items} {
    git fetch -q origin +refs/heads/main:refs/remotes/origin/main
    set main [git rev-parse origin/main]
    if {[file exists $wt]} {catch {git worktree remove --force $wt}; file delete -force $wt}
    git worktree prune
    git worktree add -q --detach $wt $main
    set i 0
    foreach item $items {
        set commit [dict get $item commit]
        if {[git rev-list $main..$commit] eq ""} {
            return -code error -errorcode [list LAND $i "the branch has no commit that main does not have"] empty
        }
        set before [exec git -C $wt rev-parse HEAD^{tree}]
        if {[catch {exec -ignorestderr git -C $wt -c rerere.enabled=false -c commit.gpgsign=false -c core.hooksPath=/dev/null merge -q --no-ff -m [mergeWords $item] $commit >@ stderr}]} {
            set left [split [exec git -C $wt diff --name-only --diff-filter=U] \n]
            catch {exec git -C $wt merge --abort}
            return -code error -errorcode [list LAND $i "the branch does not merge with main: a conflict in [join $left {, }]. Merge main into the branch, sign that merge, and push it again"] conflict
        }
        # A branch whose work main has in another form changes nothing. A
        # later branch of a stack can be empty by the work of an earlier
        # one: it goes along, and a half of a failed stack checks it alone.
        if {$i == 0 && [exec git -C $wt rev-parse HEAD^{tree}] eq $before} {
            return -code error -errorcode [list LAND $i "a merge with main changes nothing: the work of the branch is on main already"] empty
        }
        incr i
    }
    return $main
}

# The message of the merge of an item: its branch and its last subject.
proc land::mergeWords {item} {
    set commit [dict get $item commit]
    set name [regsub {^land/} [expr {[dict get $item branch] eq "" ? [dict get $item ref] : [dict get $item branch]}] ""]
    return "Merge $name: [git log -1 --format=%s $commit]"
}

# 1 when the tests take the place of GitHub. It works only when origin is a
# folder of this machine, so it switches nothing off in a real land.
proc land::standIn {} {
    expr {[info exists ::env(ZTK_LAND_FAKE)] && ![catch {git remote get-url origin} url] && [file isdirectory $url]}
}

# The commits base..commit with no valid signature, as {SHA WHY}. GitHub checks
# the signature. The committer must be the account of the owner, as each agent
# signs with a key of that account: the author is free text. A commit that
# GitHub signed itself (web-flow) does not count: anybody with a right to write
# can make one on the website.
proc land::unsigned {base commit} {
    if {[standIn]} {
        if {![info exists ::env(ZTK_LAND_FAKE_UNSIGNED)]} return
        return [lmap c [split [git rev-list $base..$commit] \n] {if {[git log -1 --format=%s $c] ni $::env(ZTK_LAND_FAKE_UNSIGNED)} continue; list $c unsigned}]
    }
    set out {}
    foreach c [split [git rev-list $base..$commit] \n] {
        if {[catch {exec gh api repos/{owner}/{repo}/commits/$c --jq {[.commit.verification.verified, .commit.verification.reason, (.committer.login // "")] | @tsv}} got]} {
            # No answer is no "no": the branch waits for the next pass.
            return -code error -errorcode {LAND ASK} "GitHub gives no answer about [string range $c 0 9]"
        }
        lassign [split $got \t] good why who
        if {$good ne "true"} {lappend out [list $c $why]} elseif {$who ne "beetlebugorg"} {lappend out [list $c "signed by $who"]}
    }
    return $out
}
proc land::unsignedWords {list} {
    return "a commit has no valid signature: [join [lmap u $list {string cat [string range [lindex $u 0] 0 9] " (" [lindex $u 1] ")"}] {, }]. Its author signs it (./sign setup NAME FOLDER in agent-identity, then git commit --amend or git rebase --exec), and pushes the branch again"
}

# The merges of base..commit whose text does not list the commits that
# they merge (ztk#2602), as {SHA NUMBER}, NUMBER the commits that it does
# not name. The list has a line `- SHA TITLE (AUTHOR)` for each commit of
# the merged side that is no merge, the oldest first, as
#   git log --reverse --no-merges --format="- %h %s (%an)" FIRST..SECOND
# gives it; with more than 50 such commits the first 50 are enough. The
# merges that main has stay as they are.
proc land::unlisted {base commit} {
    set out {}
    foreach m [split [git rev-list --merges $base..$commit] \n] {
        if {$m eq ""} continue
        set parents [lrange [git rev-list --parents -n 1 $m] 1 end]
        set named [lmap {- h} [regexp -all -inline -line {^- ([0-9a-f]{7,40}) } [git log -1 --format=%B $m]] {set h}]
        set missing 0
        foreach p [lrange $parents 1 end] {
            foreach c [lrange [split [git rev-list --reverse --no-merges [lindex $parents 0]..$p] \n] 0 49] {
                if {$c eq ""} continue
                set found 0
                foreach h $named {if {[string equal -length [string length $h] $h $c]} {set found 1; break}}
                if {!$found} {incr missing}
            }
        }
        if {$missing} {lappend out [list $m $missing]}
    }
    return $out
}
proc land::unlistedWords {list} {
    return "a merge does not list the commits that it merges: [join [lmap u $list {string cat [string range [lindex $u 0] 0 9] " (" [lindex $u 1] " not named)"}] {, }]. Below its title goes one line for each, the oldest first, as `git log --reverse --no-merges --format=\"- %h %s (%an)\" FIRST..SECOND` gives them, the first 50 when there are more. Its author writes them (git commit --amend for a merge at the tip, or the merge again), signs it, and pushes the branch again"
}

# The id of a run whose full CHECK has not finished, "" when none runs, or
# "unknown" when GitHub can not be asked. A hand land from a host calls it
# before it moves main: a full check of CI runs a branch against its base
# for up to 60 minutes, and a fast land in that time moves main under it, so
# the full run is thrown away (ztk#2568). In CI the order of the jobs of
# land.yml gives the same promise, so CI does not call it. A test sets
# ZTK_LAND_FULL. With no gh it returns "", so such a host lands as before. An error returns "unknown", and the land waits (fail
# closed): a fast land is then only slower, never a lost run.
proc land::fullInFlight {} {
    if {[info exists ::env(ZTK_LAND_FULL)]} {return [expr {$::env(ZTK_LAND_FULL) ne "0" ? "test" : ""}]}
    if {[info exists ::env(GITHUB_ACTIONS)] || [standIn] || [auto_execok gh] eq ""} {return ""}
    if {[catch {
        set runs [exec gh api "repos/{owner}/{repo}/actions/workflows/land.yml/runs?per_page=15" \
            --jq {.workflow_runs[] | select(.status != "completed") | .id}]
        set hit ""
        foreach id [split $runs \n] {
            if {$id eq ""} continue
            # The full check job is "Check the branches land/* (a full run)";
            # the publish job "Push and comment (a full run)" is not it.
            set live [exec gh api "repos/{owner}/{repo}/actions/runs/$id/jobs" \
                --jq {.jobs[] | select(.status != "completed") | .name}]
            foreach name [split $live \n] {if {[string match {Check *(a full run)} $name]} {set hit $id}}
        }
        set hit
    } res]} {
        puts "land: cannot tell if a full run is in flight ($res): the fast lane waits (fail closed)"
        return unknown
    }
    return $hit
}

# "" when the branch (one item) can move main forward onto BASE: the tip has
# BASE below it, and no commit between them merges main in place of a
# rebase. Such a merge has main as a later parent. A merge of a branch into
# main has main as its first parent, and it is good: a train of several
# branches is made of them. Else a sentence for the author. Asked before the
# first check, so a branch that is not on the newest main hears it at once,
# not after a 60 minute run (ztk#2568).
proc land::landable {items base} {
    if {[llength $items] != 1} {
        return "a stack does not land as one any more: push [names $items] one branch at a time, each on the newest main"
    }
    set item [lindex $items 0]
    set tip [dict get $item commit]
    if {[catch {git merge-base --is-ancestor $base $tip}]} {
        return "bring [dict get $item ref] onto the newest main [string range $base 0 9], sign your commits, and push land/ again"
    }
    foreach c [split [git rev-list --merges $base..$tip] \n] {
        if {$c eq ""} continue
        foreach p [lrange [split [git log -1 --format=%P $c] " "] 1 end] {
            if {![catch {git merge-base --is-ancestor $p $base}]} {
                return "[dict get $item ref] merges main into itself ([string range $c 0 9]): rebase your own commits, in place of a merge of main, and push land/ again"
            }
        }
    }
    return ""
}

# The lander makes no commit. Main moves forward to the branch tip (a
# fast-forward), so main gets only the commits of the people who did the
# work, with their own signature, and github-actions authors nothing. The
# tip must have the checked main BASE below it, and its tree must be the one
# the checks saw. Returns the tip on a push, or raises LAND FORWARD with a
# sentence for the author. A stack does not go in as one: one branch at a
# time, each on the newest main (ztk#2568).
proc land::forward {wt items base} {
    if {[llength $items] != 1} {
        return -code error -errorcode {LAND FORWARD} \
            "a stack does not land as one any more: push [names $items] one branch at a time, each on the newest main"
    }
    set item [lindex $items 0]
    set tip [dict get $item commit]
    if {[catch {git merge-base --is-ancestor $base $tip}]} {
        return -code error -errorcode {LAND FORWARD} \
            "bring [dict get $item ref] onto the newest main [string range $base 0 9], sign your commits, and push land/ again"
    }
    if {[git rev-parse $tip^{tree}] ne [exec git -C $wt rev-parse HEAD^{tree}]} {
        return -code error -errorcode {LAND FORWARD} \
            "the tip of [dict get $item ref] is not the tree the checks saw: rebase on the newest main, sign, and push land/ again"
    }
    if {[catch {exec git -C $wt push -q origin $tip:refs/heads/main 2>@1} err]} {
        # A change in .github/workflows/ can not be pushed to main by some
        # job tokens (GitHub refuses it), and the 403 says nothing useful.
        # Name it, so a person lands it from a host with a key (ztk#2568).
        foreach f [split [git diff --name-only $base $tip] \n] {
            if {[string match .github/workflows/* $f]} {
                return -code error -errorcode {LAND FORWARD} "[dict get $item ref] changes a workflow file ($f): the job token may not be allowed to push it to main ($err). Land it from a host with a key, or ask an owner"
            }
        }
        return -code error "push of [dict get $item ref] failed: $err"
    }
    return $tip
}

# ZTK_LAND_FAKE=SECONDS is for the tests of this tool (tools/test/land-
# workflow.tcl): each check sleeps SECONDS in place of running, and a land
# pushes and comments on nothing (standIn). It works only with a local
# origin, so it switches nothing off in a real land.
proc land::fake {} {
    if {[info exists ::env(ZTK_LAND_FAKE)]} {return $::env(ZTK_LAND_FAKE)}
    return ""
}

# ZTK_LAND_FAKE_FAIL is a list of NAME or NAME=KIND: with ZTK_LAND_FAKE, the
# check NAME fails. The only kind so far is fail.
proc land::fakeFail {name} {
    if {[fake] eq "" || ![info exists ::env(ZTK_LAND_FAKE_FAIL)]} {return ""}
    foreach w $::env(ZTK_LAND_FAKE_FAIL) {
        lassign [split $w =] n kind
        if {$n eq $name} {return fail}
    }
    return ""
}

# Runs the checks in the worktree, one line for each. Gives a list of
# {name state seconds note}.
proc land::runChecks {wt names wrap logs {stop {}}} {
    variable checks
    set out {}
    foreach n $names {
        # Past the limit of a full run (-limit), the next check does not
        # start, and the run fails with the row "limit".
        if {$::land::deadline && [clock seconds] >= $::land::deadline} {
            lappend out [list $n limit 0 "past the limit of the full run"]
            puts [format "limit %-12s past the limit of the full run" $n]
            break
        }
        lassign [dict get $checks $n] needs command
        if {$n eq "build" && [dict exists $::land::partBuild $::land::part]} {set command [dict get $::land::partBuild $::land::part]}
        set miss [lmap p $needs {if {[auto_execok $p] ne ""} continue; set p}]
        if {[llength $miss]} {
            lappend out [list $n skip 0 "no [join $miss {, }] on the PATH"]
            puts [format "skip  %-12s no %s on the PATH" $n [join $miss {, }]]
            continue
        }
        set log [file join $logs $n.log]
        set t0 [clock seconds]
        if {[fake] ne ""} {
            exec sleep [fake]
            set ff [fakeFail $n]
            set code [expr {$ff ne "" ? 1 : 0}]
            set ch [open $log w]; puts $ch "$n [expr {$code ? {failed (fake)} : {ok (fake)}}]"; close $ch
        } else {
            set code [catch {exec sh -c "cd [shq $wt] && $wrap sh -c [shq $command] > [shq $log] 2>&1"}]
            # A cache with a manifest of an output that went fails each
            # build until the manifest goes, whatever took the output. The
            # lander empties the manifests once and runs the check again.
            if {$code && [set fault [cacheFault $log]] ne ""} {
                puts [format "cache %-12s %s: empty the manifests of the Zig cache, and run it again" $n [string range $fault 0 119]]
                flush stdout
                emptyManifests [localCache $wt]
                set code [catch {exec sh -c "cd [shq $wt] && $wrap sh -c [shq $command] > [shq $log] 2>&1"}]
            }
        }
        set secs [expr {[clock seconds] - $t0}]
        set state [expr {$code ? "fail" : "ok"}]
        set note ""
        if {$code} {
            # The last line of the log says why.
            set f [open $log]
            set lines [split [string trimright [read $f]] \n]
            close $f
            set note [string range [lindex $lines end] 0 119]
        }
        puts [format "%-5s %-12s %4d s  %s" $state $n $secs $note]
        if {$n eq "build" && $secs > 300} {
            # A build of more than 5 min is a miss of the cache.
            set cache [file join $wt .zig-cache]
            set to [expr {[file type $cache] eq "link" ? [file readlink $cache] : $cache}]
            set size ?
            catch {set size [lindex [exec du -sm $cache/] 0]}
            puts "land: the build took $secs s: a miss of the cache? .zig-cache -> $to ($size MB); the slot sets ZIG_LOCAL_CACHE_DIR"
        }
        flush stdout
        lappend out [list $n $state $secs $note]
        # A failed build leaves no program for the other checks.
        if {$n eq "build" && $code} break
        # A check that passes on main and has no fixer fails the land: the
        # checks after it cannot change that (`stop`).
        if {$code && $n in $stop} {
            puts "land: $n passes on main: the land fails, and the checks after it do not run"
            break
        }
    }
    return $out
}

# The checks with no fixer that passed on main at the commit `base`, as
# GITDIR/ztk-land/main-BASE.tsv knows them. It runs no check.
proc land::okOnMain {dir base} {
    variable fixers
    set f [file join $dir main-$base.tsv]
    if {![file exists $f]} {return {}}
    set ch [open $f]
    set out {}
    foreach line [split [read $ch] \n] {
        if {[llength $line] == 2 && [lindex $line 1] eq "ok" && ![dict exists $fixers [lindex $line 0]]} {lappend out [lindex $line 0]}
    }
    close $ch
    return $out
}

# The state of the checks `names` on main at the commit `base`, as a
# dict: name -> ok, fail, skip, or none (no build of main). The file
# GITDIR/ztk-land/main-BASE.tsv keeps the states, so each check runs at
# most once for each commit of main.
proc land::onMain {dir base names wrap} {
    set f [file join $dir main-$base.tsv]
    foreach old [glob -nocomplain -directory $dir main-*.tsv main-*.fail] {
        if {![string match main-$base.* [file tail $old]]} {file delete $old}
    }
    set known [dict create]
    if {[file exists $f]} {
        set ch [open $f]
        foreach line [split [read $ch] \n] {if {[llength $line] == 2} {dict set known {*}$line}}
        close $ch
    }
    set todo [lmap n $names {if {[dict exists $known $n]} continue; set n}]
    if {[llength $todo]} {
        puts "land: run [join $todo {, }] on main [string range $base 0 9]"
        set wt [file join [workRoot] ztk-land-main-[pid]]
        set logs [file join $dir logs-main-[pid]]
        try {
            if {[file exists $wt]} {catch {git worktree remove --force $wt}; file delete -force $wt}
            git worktree add -q --detach $wt $base
            linkCache $wt [cacheDir]
            file delete -force $logs
            file mkdir $logs
            set run [concat build [lmap n $todo {if {$n eq "build"} continue; set n}]]
            # A failed build of main runs one more time: a build can die
            # of the memory cap of a slot.
            for {set k 0} {$k < 2} {incr k} {
                set got [dict create]
                foreach r [runChecks $wt $run $wrap $logs] {dict set got [lindex $r 0] [lindex $r 1]}
                if {[dict get $got build] eq "ok"} break
                puts "land: the build of main failed: build it again"
            }
            # With no build of main, a check has the state "unknown", and
            # the file does not keep it.
            set ch [open $f a]
            foreach n $todo {
                set st [expr {[dict exists $got $n] ? [dict get $got $n] : "unknown"}]
                dict set known $n $st
                if {$st ne "unknown"} {puts $ch "$n $st"}
                if {$st eq "fail"} {
                    set fc [open [file join $dir main-$base.$n.fail] w]
                    puts -nonewline $fc [join [failLines [file join $logs $n.log] $wt] \n]
                    close $fc
                }
            }
            close $ch
        } finally {
            catch {git worktree remove --force $wt}
            file delete -force $wt
            catch {git worktree prune}
        }
    }
    dict filter $known script {n -} {expr {$n in $names}}
}

# The failure lines of the log `log` of a check run in the worktree
# `wt`: each line that names an error, a failure, a panic, or an abort,
# with the path of the worktree as WT and the parts that change from run
# to run made steady. A check that fails on main too stops a branch that
# adds a line (the lander of ztcl does the same).
proc land::failLines {log wt} {
    if {![file exists $log]} {return {}}
    set f [open $log]
    set text [read $f]
    close $f
    set out {}
    foreach line [split $text \n] {
        set line [string trim $line]
        if {![regexp -nocase {error|fail|panic|abort|differ} $line]} continue
        if {[summary $line]} continue
        lappend out [steady [string map [list $wt WT] $line]]
    }
    lsort -unique $out
}

# True for a line of counts or of the steps of the build, with no name
# of a test: the summary of zig build ("Build Summary: 64/66 steps
# succeeded (1 failed); 2237/2264 tests passed"), the counts of a step
# ("+- run test 276 pass, 28 skip, 1 crash (305 total)"), "transitive
# failure", and the failed command. They differ when a branch adds a
# test, so they are no failure of the branch.
proc land::summary {line} {
    expr {[regexp {^Build Summary: } $line]
        || [regexp {^[-+| ]*run test .*\(\d+ total\)$} $line]
        || [regexp {^[-+| ]*(\S+ )*transitive failure$} $line]
        || [regexp {^error: the following build command (failed|exited)} $line]
        || [regexp {^failed command: } $line]
        || [regexp {^\d+ passed; \d+ skipped; \d+ failed\.?$} $line]}
}

# LINE with the parts that change from run to run made fixed: a hash, a
# time, a temp file or folder, a size in bytes, an address, and a
# folder named by numbers.
proc land::steady {line} {
    regsub -all {0x[0-9a-f]+} $line A line
    regsub -all {[0-9a-f]{16,}} $line H line
    regsub -all {\m[0-9]+(\.[0-9]+)? ?(ns|us|ms|s|m)\M} $line T line
    regsub -all {/tmp/[^/\s:']+} $line /tmp/X line
    regsub -all {\m[0-9]+ (bytes|B|KB|MB|GB)\M} $line {S \1} line
    regsub -all {/[0-9]+(-[0-9]+)*(?=/)} $line /N line
    regsub -all {(-[a-z]+)-[0-9]+(?=/|$|\s)} $line {\1-N} line
    regsub -all {(thread|pid) [0-9]+} $line {\1 N} line
    return $line
}

# The failure lines of the check `name` of the log `log` that main has
# not at the commit `base`: empty when main has each one, or when the
# lander kept no lines of main for the check.
proc land::newFails {dir base log wt name} {
    set f [file join $dir main-$base.$name.fail]
    if {![file exists $f]} {return {}}
    set ch [open $f]
    set main [split [read $ch] \n]
    close $ch
    lmap l [failLines $log $wt] {if {$l in $main} continue; set l}
}

# Links the shared Zig cache into a worktree: a link where the
# host allows one, else the variable of Zig.
proc land::linkCache {wt cache} {
    if {[catch {file link -symbolic [file join $wt .zig-cache] $cache}]} {
        set ::env(ZIG_LOCAL_CACHE_DIR) $cache
        file mkdir [file join $wt .zig-cache]
    }
}

# The table of the checks of a run, and the checks that fail on main too.
proc land::table {rows onMain} {
    set text "| Check | State | Time | Note |\n|---|---|---|---|\n"
    foreach r $rows {
        lassign $r n state s note
        if {$n in $onMain} {set state "fail, on main too"}
        append text "| $n | $state | $s s | [string map {| /} $note] |\n"
    }
    if {[llength $onMain]} {
        append text "\nThese checks fail on main too, so they do not stop the land: [join $onMain {, }].\n"
    }
    return $text
}

# The shared Zig cache of the repo: $ZTK_ZIG_CACHE, else
# ~/Projects/.cache/ztk-zig. Agents never delete it; the lander prunes
# the oldest outputs (o/) when it has more than `limit` GB.
# The folder of the worktrees of the lander and of tools/start.tcl:
# $DEV_WORKTREES, else /data/fx when the host has it (a second disk),
# else the folder of the main checkout.
proc land::workRoot {} {
    variable root
    if {[info exists ::env(DEV_WORKTREES)] && $::env(DEV_WORKTREES) ne ""} {return $::env(DEV_WORKTREES)}
    if {[file isdirectory /data/fx]} {return /data/fx}
    file dirname [file dirname [file normalize [file join $root [git rev-parse --git-common-dir]]]]
}

proc land::cacheDir {} {
    if {[info exists ::env(ZTK_ZIG_CACHE)] && $::env(ZTK_ZIG_CACHE) ne ""} {return $::env(ZTK_ZIG_CACHE)}
    file join $::env(HOME) Projects .cache ztk-zig
}

proc land::prune {cache limit} {
    if {[catch {exec du -sm $cache/} du] || [lindex $du 0] <= $limit * 1024} return
    set total [lindex $du 0]
    puts "land: the Zig cache has $total MB: prune it"
    # A manifest of h/ names its output in o/, and a step whose output is
    # gone fails ("unable to load options.zig: FileNotFound") in place of
    # a new run, until its manifest goes. So the manifests go first: a
    # prune that stops on the way leaves outputs that no manifest names,
    # and never a manifest with no output. Each step checks its inputs
    # again, once.
    emptyManifests $cache
    set dirs [lsort -index 0 -integer [lmap d [glob -nocomplain -directory [file join $cache o] *] {
        list [file mtime $d] $d
    }]]
    foreach entry $dirs {
        if {$total <= $limit * 1024 * 2 / 3} break
        set d [lindex $entry 1]
        if {![catch {exec du -sm $d} m]} {incr total -[lindex $m 0]}
        file delete -force $d
    }
    # A build of an agent that shares the cache can write a manifest of an
    # output that went while the prune ran.
    emptyManifests $cache
}

# Deletes PATH.old-PID, which a rename of PATH left behind when its process
# stopped before the delete: du of the cache never counts it, and nobody
# else deletes it. The folder of a process that still runs stays.
proc land::dropOld {path} {
    foreach old [glob -nocomplain -directory [file dirname $path] -- "[file tail $path].old-*"] {
        if {[regexp {\.old-(\d+)$} $old - pid] && ($pid == [pid] || ![alive $pid])} {
            catch {file delete -force $old}
        }
    }
}

# The Zig cache of the builds in the worktree `wt`.
proc land::localCache {wt} {
    if {[info exists ::env(ZIG_LOCAL_CACHE_DIR)] && $::env(ZIG_LOCAL_CACHE_DIR) ne ""} {return $::env(ZIG_LOCAL_CACHE_DIR)}
    file join $wt .zig-cache
}

# Empties h/ of the Zig cache `cache`. The rename is one step, so a build
# sees all of the old manifests or none of them.
proc land::emptyManifests {cache} {
    set h [file join $cache h]
    dropOld $h
    if {![file isdirectory $h]} return
    set old $h.old-[pid]
    file rename $h $old
    file mkdir $h
    file delete -force $old
}

# Gives the line of the log `log` that says that the Zig cache names an
# output that is gone, or "": an output of o/ went, and its manifest in
# h/ stayed. A file that the code imports and that is missing gives the
# first form too: then the check runs twice, and fails twice.
proc land::cacheFault {log} {
    if {[catch {open $log} ch]} {return ""}
    set text [read $ch]
    close $ch
    foreach re {
        {unable to load [^\n]*: FileNotFound[^\n]*}
        {FileNotFound[^\n]*[/\\]o[/\\][0-9a-f]{32}[^\n]*}
        {checking cache failed[^\n]*}
    } {
        if {[regexp $re $text line]} {return $line}
    }
    return ""
}

# The issues that the commits base..head name: number -> 1 when a commit
# closes it (Closes, Fixes, Resolves #N), else 0.
proc land::issues {wt base head} {
    set out [dict create]
    set text [exec git -C $wt log --format=%B $base..$head]
    # The list of a merge names the titles of other commits (ztk#2602).
    regsub -all -line {^- [0-9a-f]{7,40} .*$} $text "" text
    # Only the forms "Closes #N", "Fixes #N", "Resolves #N", "Refs #N",
    # and "Part of #N" name an issue of the work. A bare "#15" can be the
    # number of a test or of a TIP.
    foreach {- verb n} [regexp -all -inline -nocase {\m(close[sd]?|fix(?:e[sd])?|resolve[sd]?|refs?|part of)\s+#(\d+)\M} $text] {
        set closes [regexp -nocase {^(close|fix|resolve)} $verb]
        if {![dict exists $out $n] || $closes} {dict set out $n $closes}
    }
    return $out
}

# The open milestone with a version name that ships next.
proc land::milestone {} {
    set jq {[.[] | select(.title | test("^v[0-9]"))] | sort_by(.due_on // "9999", .number) | .[0].title // ""}
    if {[catch {exec gh api "repos/{owner}/{repo}/milestones?state=open&per_page=100" --jq $jq} m]} {return ""}
    return $m
}

# Posts `text` on each issue, and closes the issues that a commit closes
# when `close` is 1.
proc land::tell {dir issues text close} {
    if {$::land::quiet} return
    set f [file join $dir comment.md]
    set ch [open $f w]
    puts -nonewline $ch $text
    close $ch
    dict for {n closes} $issues {
        if {[catch {exec gh issue comment $n --body-file $f} err]} {puts "land: no comment on #$n: $err"}
        if {$close && $closes} {
            # The milestone of a release shows what the release has.
            # An issue of a release that is out stays there.
            set m [milestone]
            if {![catch {exec gh issue view $n --json milestone -q .milestone.title 2>@1} has] && [regexp {^v\d} $has] && $has ne $m} {set m ""}
            if {$m ne "" && [catch {exec gh issue edit $n --milestone $m 2>@1} err]} {puts "land: #$n does not go into $m: $err"}
            catch {exec gh issue close $n}
        }
    }
    file delete $f
}

proc land::addLine {path text} {
    set ch [open $path a]
    puts $ch $text
    close $ch
}

# Lands one ref with the options `o`. Gives 1 when it landed.
proc land::gitdir {} {
    variable root
    file normalize [file join $root [git rev-parse --git-common-dir]]
}

# Gives the item of a ref: a dict with the ref, the branch land/NAME (or
# no branch), and the commit.
proc land::resolve {ref} {
    set branch ""
    if {[string match land/* $ref]} {
        set branch $ref
        git fetch -q origin +refs/heads/$ref:refs/remotes/origin/$ref
        set commit [git rev-parse refs/remotes/origin/$ref]
    } elseif {[catch {git rev-parse --verify -q $ref^{commit}} commit]} {
        error "no branch or commit $ref"
    }
    dict create ref $ref branch $branch commit $commit
}

# 1 when a branch land/NAME can land after a compile check only: its
# base is main, or main did not change its files since its base. The
# session that pushes it runs the tests first.
proc land::fast {item main} {
    if {[dict get $item branch] eq ""} {return 0}
    set commit [dict get $item commit]
    set base [git merge-base $commit $main]
    set mine [split [git diff --name-only $base $commit] \n]
    # A deep file (build.zig, a workflow, the lander) always takes the full
    # checks, even on a branch that is on main (ztk#2568).
    foreach f $mine {if {$f ne "" && [matches $::land::deep $f]} {return 0}}
    if {$base eq $main} {return 1}
    # A full run of this tip passed on a later main: only the changes of
    # main since that one count.
    set passed [passedBase $commit]
    if {$passed ne "" && ![catch {git merge-base --is-ancestor $passed $main}]} {set base $passed}
    if {$base eq $main} {return 1}
    foreach f [split [git diff --name-only $base $main] \n] {
        if {$f ne "" && $f in $mine} {return 0}
    }
    return 1
}

# The record of the full runs that passed while main moved, so that
# they did not land: GITDIR/ztk-land/passed, one line "TIP BASE" for
# each. The next pass takes the fast path for TIP when main did not
# change its files since BASE: else a large branch never lands.
proc land::passedBase {tip} {
    set f [file join [gitdir] ztk-land passed]
    if {![file exists $f]} {return ""}
    set ch [open $f]; set lines [split [read $ch] \n]; close $ch
    set base ""
    foreach l $lines {
        if {[regexp {^([0-9a-f]{40}) ([0-9a-f]{40})$} $l -> t b] && $t eq $tip} {set base $b}
    }
    return $base
}

proc land::rememberPass {items base} {
    if {![regexp {^[0-9a-f]{40}$} $base]} return
    set dir [file join [gitdir] ztk-land]
    file mkdir $dir
    foreach item $items {
        set c [dict get $item commit]
        if {[regexp {^[0-9a-f]{40}$} $c]} {addLine [file join $dir passed] "$c $base"}
    }
}

proc land::names {items} {
    join [lmap item $items {format "%s (%s)" [dict get $item ref] [string range [dict get $item commit] 0 9]}] {, }
}

# Rebases the stack `items` on main, checks it, and pushes it to main.
# Mode "build" builds only; mode "full" runs the checks of the changed
# areas. Gives a dict: result (landed, failed, moved, dry, or conflict),
# base, sha, rows, onMain, and for a conflict the index and the message.
# Appends one line to the record of the lander builds,
# /data/fx/lander-events.log ($DEV_LAND_EVENTS), when its folder exists:
#   HH:MM START repo run-id path branches issues
#   HH:MM END repo run-id LANDED sha|FAILED check minutes
proc land::event {text} {
    if {$::land::quiet} return
    set f [expr {[info exists ::env(DEV_LAND_EVENTS)] ? $::env(DEV_LAND_EVENTS) : "/data/fx/lander-events.log"}]
    if {![file isdirectory [file dirname $f]]} return
    if {[catch {
        set ch [open $f a]
        puts $ch "[clock format [clock seconds] -format %H:%M] $text"
        close $ch
    } err]} {puts "land: no event line: $err"}
}

proc land::attempt {items o mode} {
    set id [clock format [clock seconds] -format %H%M%S]-[pid]
    set path [expr {$mode eq "build" ? "fast" : [llength $items] > 1 ? "stack" : "full"}]
    set nums {}
    git fetch -q origin +refs/heads/main:refs/remotes/origin/main
    foreach item $items {
        catch {lappend nums {*}[lmap n [dict keys [issuesOf $item [git rev-parse origin/main]]] {set n "#$n"}]}
    }
    event "START ztk $id $path [join [lmap item $items {dict get $item ref}] ,] [expr {[llength $nums] ? [join [lsort -unique $nums] ,] : "-"}]"
    set t0 [clock seconds]
    set ::land::deadline [expr {$mode eq "full" && [dict get $o limit] > 0 ? $t0 + 60 * [dict get $o limit] : 0}]
    try {
        set out [attemptRuns $items $o $mode]
    } on error {msg opts} {
        event "END ztk $id FAILED error [expr {([clock seconds] - $t0) / 60}]"
        return -options $opts $msg
    }
    set mins [expr {([clock seconds] - $t0) / 60}]
    switch [dict get $out result] {
        landed {event "END ztk $id LANDED [string range [dict get $out sha] 0 9] $mins"}
        dry {event "END ztk $id DRY passed $mins"}
        conflict {event "END ztk $id FAILED rebase $mins"}
        moved {event "END ztk $id FAILED main-moved $mins"}
        refuse {event "END ztk $id REFUSED bring-onto-main $mins"}
        wait {event "END ztk $id WAIT full-in-flight $mins"}
        limit {event "END ztk $id FAILED limit $mins"}
        default {
            set bad [lmap r [dict get $out rows] {if {[lindex $r 1] ne "fail" || [lindex $r 0] in [dict get $out onMain]} continue; lindex $r 0}]
            event "END ztk $id FAILED [expr {[llength $bad] ? [join $bad ,] : "checks"}] $mins"
        }
    }
    return $out
}

proc land::attemptRuns {items o mode} {
    dict with o {}
    set dir [file join [gitdir] ztk-land]
    set wt [file join [workRoot] ztk-land]
    set logs [file join $dir logs]
    set out [dict create result moved rows {} onMain {} unknown {} base "" sha ""]
    # Ask before the first check: a tip that has not the newest main below
    # it, or that merges main in place of a rebase, can not move main
    # forward, so the author hears it at once, not after a 60 minute run
    # (ztk#2568).
    git fetch -q origin +refs/heads/main:refs/remotes/origin/main
    set why [landable $items [git rev-parse origin/main]]
    if {$why ne ""} {
        set ::land::early 1
        return [dict replace $out result refuse index 0 message $why kind rebase]
    }
    for {set try 1} {$try <= $tries} {incr try} {
        if {[catch {prepare $wt $items} base opts]} {
            set ec [dict get $opts -errorcode]
            if {[lindex $ec 0] ne "LAND"} {return -options $opts $base}
            return [dict replace $out result conflict index [lindex $ec 1] message [lindex $ec 2]]
        }
        linkCache $wt [cacheDir]
        dict set out base $base
        set names build
        if {$mode eq "full"} {
            set files [split [exec git -C $wt diff --name-only $base HEAD] \n]
            set names [plan $files $tksuite]
            if {$::land::part ne ""} {set names [ofPart $names $::land::part]}
        }
        puts "land: [names $items] on main [string range $base 0 9], run $try ($mode): [join $names {, }]"
        file delete -force $logs
        file mkdir $logs
        set stop [expr {$mode eq "full" ? [okOnMain $dir $base] : {}}]
        set rows [runChecks $wt $names $wrap $logs $stop]
        set failed [lmap r $rows {if {[lindex $r 1] ne "fail"} continue; lindex $r 0}]
        # A failed check with a fixer (format, generated files): the lander
        # tries the fix only to name it. It has no key, so the author makes
        # the commit. A stack goes in halves until one branch is left.
        if {[llength $failed] && $mode eq "full" && [llength $items] == 1} {
            set fixed [autoFix $wt $base $failed]
            if {[llength $fixed]} {
                return [dict replace $out result conflict index 0 rows $rows message "[join $fixed {, }] fails, and a tool repairs it (zig fmt, or the tool of the generated file): run it, commit and sign, and push again"]
            }
        }
        set code [expr {[llength $failed] > 0}]
        set onMain {}
        set unknown {}
        # A run past the limit fails, and its checks do not run on main.
        if {[llength [lsearch -all -index 1 $rows limit]]} {
            dict set out rows $rows
            dict set out result limit
            break
        }
        # A failed build fails the land: main has no say on it.
        if {$code && $mode eq "full" && "build" ni $failed} {
            set states [onMain $dir $base $failed $wrap]
            set onMain {}
            foreach n [dict keys [dict filter $states value fail]] {
                set new [newFails $dir $base [file join $logs $n.log] $wt $n]
                if {[llength $new]} {
                    puts "land: $n fails on main too, and the branch adds these lines:"
                    foreach l [lrange $new 0 9] {puts "    $l"}
                    continue
                }
                lappend onMain $n
            }
            # A check with no result on main does not stop the land when
            # the branch changes no tool that the check names. The check
            # of main after the land finds a real break.
            set changed [split [exec git -C $wt diff --name-only $base HEAD] \n]
            foreach n [dict keys [dict filter $states value unknown]] {
                set tools [regexp -all -inline {tools/[\w./-]+} [lindex [dict get $::land::checks $n] 1]]
                if {[llength [lmap t $tools {if {$t ni $changed} continue; set t}]]} continue
                lappend unknown $n
                lappend onMain $n
            }
            if {[llength $onMain] == [llength $failed]} {set code 0}
        }
        dict set out unknown $unknown
        dict set out rows $rows
        dict set out onMain $onMain
        dict set out sha [exec git -C $wt rev-parse HEAD]
        dict set out tree [exec git -C $wt rev-parse HEAD^{tree}]
        if {$code} {dict set out result failed; break}
        if {$dry} {dict set out result dry; break}
        if {$::land::handoff ne ""} {dict set out result handoff; break}
        git fetch -q origin +refs/heads/main:refs/remotes/origin/main
        set index 0
        foreach item $items {
            if {[catch {unsigned $base [dict get $item commit]} odd]} {puts "land: $odd: the next pass"; return $out}
            if {[llength $odd]} {return [dict replace $out result conflict index $index message [unsignedWords $odd]]}
            set odd [unlisted $base [dict get $item commit]]
            if {[llength $odd]} {return [dict replace $out result conflict index $index message [unlistedWords $odd]]}
            incr index
        }
        # The lander makes no commit: it moves main forward to the branch
        # tip when the tip has the checked main below it, else it asks the
        # author to bring the branch onto the newest main (ztk#2568). No
        # retry: a moved main is not a fast-forward, so a second run of the
        # same tip does not change it.
        # A hand land from a host (-watch, or ./dev land) waits while a full
        # check of CI runs: else it moves main under that 60 minute run and
        # throws it away (ztk#2568). In CI the order of the jobs of land.yml
        # gives this, so fullInFlight asks GitHub only here, for the host.
        if {$mode eq "build"} {
            set holder [fullInFlight]
            if {$holder ne ""} {
                puts "land: [names $items]: a full check of CI is in flight (run $holder): the fast land waits for its end, up to 60 minutes"
                return [dict replace $out result wait]
            }
        }
        if {[git rev-parse origin/main] ne $base} {
            return [dict replace $out result refuse index 0 message \
                "bring [dict get [lindex $items 0] ref] onto the newest main [string range [git rev-parse origin/main] 0 9], sign your commits, and push land/ again" kind rebase]
        }
        if {[catch {forward $wt $items $base} sha opts]} {
            if {[dict get $opts -errorcode] eq {LAND FORWARD}} {return [dict replace $out result refuse index 0 message $sha kind rebase]}
            puts "land: no push: $sha"
            return $out
        }
        dict set out sha $sha
        dict set out result landed
        break
    }
    if {!$keep} {
        catch {git worktree remove --force $wt}
        file delete -force $wt
        catch {git worktree prune}
    }
    return $out
}

proc land::issuesOf {item main} {
    set commit [dict get $item commit]
    issues [gitdir] [git merge-base $commit $main] $commit
}

proc land::landed {items res mode secs} {
    set dir [file join [gitdir] ztk-land]
    set sha [string range [dict get $res sha] 0 9]
    set m [milestone]
    set what [expr {$mode eq "build" ? "the compile check of the fast path" : "the checks of `tools/land.tcl`"}]
    foreach item $items {
        set text "Landed in $sha[expr {$m eq "" ? "" : ", ships in $m"}]."
        if {[llength $items] > 1} {append text " It landed in a stack of [llength $items] branches: [names $items]."}
        if {[llength [dict get $res unknown]]} {append text " Main gave no result for [join [dict get $res unknown] {, }]: the check of main after the land runs them."}
        append text "\n\n<details><summary>$what ([expr {$secs / 60}] min)</summary>\n\n[table [dict get $res rows] [dict get $res onMain]]\n</details>\n"
        tell $dir [issuesOf $item [dict get $res base]] $text 1
        # The lease keeps a branch that got a new push during the land.
        if {[dict get $item branch] ne ""} {catch {git push -q --force-with-lease=refs/heads/[dict get $item branch]:[dict get $item commit] origin --delete [dict get $item branch]}}
        puts "land: [dict get $item ref] landed in $sha ($mode, [expr {$secs / 60}] min)"
    }
}

# Comments TEXT on the commit SHA of the repo.
proc land::sayOnCommit {sha text} {
    if {[catch {exec gh api "repos/{owner}/{repo}/commits/$sha/comments" -f body=$text} err]} {
        puts "land: no comment on [string range $sha 0 9]: $err"
    }
}

proc land::refused {item res why} {
    set kind [expr {[dict exists $res kind] ? [dict get $res kind] : "fail"}]
    if {$::land::handoff ne ""} {
        lappend ::land::events [list refused $item $res $why]
        set ::land::bad 1
        puts "land: [dict get $item ref] [expr {$kind eq "rebase" ? "needs the newest main" : "failed"}]: $why (handoff)"
        return
    }
    set dir [file join [gitdir] ztk-land]
    set commit [dict get $item commit]
    set base [git rev-parse origin/main]
    set ::land::bad 1
    if {!$::land::quiet} {
        addLine [file join $dir failed] $commit
        # The reason, for -waiting: one line, the newest last.
        addLine [file join $dir why] "$commit [string range [string map {\n { } \r { }} $why] 0 299]"
    }
    # A branch that only needs the newest main has not failed: the lander
    # writes one comment on the tip commit, and nothing on the issue, since
    # it comes several times a day. The hub reads comments on commits and
    # wakes the author (ztk#2568).
    if {$kind eq "rebase"} {
        puts "land: [dict get $item ref] needs the newest main: $why"
        if {!$::land::quiet} {sayOnCommit $commit $why}
        return
    }
    set bad [lmap r [dict get $res rows] {if {[lindex $r 1] ne "fail" || [lindex $r 0] in [dict get $res onMain]} continue; lindex $r 0}]
    set text "The land of `[dict get $item ref]` ([string range $commit 0 9]) failed on main [string range $base 0 9]: $why"
    if {[llength $bad]} {append text " ([join $bad {, }])"}
    append text ". The branch stays. Fix it and push it again."
    if {[llength [dict get $res rows]]} {append text "\n\n[table [dict get $res rows] [dict get $res onMain]]"}
    set issues [issuesOf $item $base]
    tell $dir $issues $text 0
    # A branch that names no issue gets the reason on its tip commit, so
    # its author sees why it waits.
    if {![dict size $issues] && !$::land::quiet} {sayOnCommit $commit $text}
    puts "land: [dict get $item ref] failed: $why[expr {[llength $bad] ? " ([join $bad {, }])" : ""}]"
}

# Lands a stack: with the checks (mode full), or with the compile check
# of the fast path (mode build). A failed stack splits in two halves, and
# each half lands alone (a bisection). Gives the items of mode build that
# main moved under in each run: they go to the full run.
proc land::stack {items o {mode full}} {
    if {![llength $items] || $::land::stop} return
    set start [clock seconds]
    set res [attempt $items $o $mode]
    set secs [expr {[clock seconds] - $start}]
    switch [dict get $res result] {
        landed {landed $items $res $mode $secs}
        handoff {handed $items $res $mode $secs}
        dry {puts "land: [names $items] passed[expr {$mode eq "build" ? " the fast path" : ""}] (-dry: no push)"}
        refuse {refused [lindex $items 0] $res [dict get $res message]}
        wait {puts "land: [names $items]: a full check is in flight: the fast land waits for the next full run"}
        conflict {
            set i [dict get $res index]
            refused [lindex $items $i] $res [dict get $res message]
            return [stack [lreplace $items $i $i] $o $mode]
        }
        failed {
            if {[llength $items] == 1} {
                if {[dict get $o dry]} {puts "land: [names $items] failed (-dry)"; set ::land::bad 1; return}
                refused [lindex $items 0] $res [expr {$mode eq "build" ? "the compile check failed" : "the checks failed (logs: [file join [gitdir] ztk-land logs])"}]
                return
            }
            set half [expr {[llength $items] / 2}]
            puts "land: the stack failed: bisect it"
            set moved [stack [lrange $items 0 $half-1] $o $mode]
            return [concat $moved [stack [lrange $items $half end] $o $mode]]
        }
        moved {
            if {$mode eq "build"} {return $items}
            foreach item $items {refused $item $res "main moved in each of [dict get $o tries] runs"}
        }
        limit {
            foreach item $items {
                refused $item $res "the full run passed its limit of [dict get $o limit] min. A change that is not deep takes the fast path once main moves: merge main in, sign that merge, and push again. A deep change (build.zig, a workflow, or the lander) always takes the full checks, so it cannot use the fast path and lands only when the full run fits the limit"
            }
        }
    }
}

# A stack that passed in a check job with no rights (-handoff): its event
# goes to the handoff, and the pass stops, since the next stack needs
# this one on main.
proc land::handed {items res mode secs} {
    lappend ::land::events [list landed $items $res $mode $secs]
    set ::land::stop 1
    puts "land: [names $items] passed: handed to the job that pushes"
}

# Writes the events of a pass with -handoff to DIR/events, or with -part
# each one to DIR/NAME.PART.land.
proc land::writeHandoff {} {
    if {$::land::part ne ""} {
        foreach e $::land::events {
            set item [lindex $e 1]
            if {[lindex $e 0] eq "landed"} {set item [lindex $item 0]}
            set name [string map {/ -} [regsub {^land/} [dict get $item ref] ""]]
            set ch [open [file join $::land::handoff $name.$::land::part.land] w]
            puts -nonewline $ch [list $::land::part $e]
            close $ch
        }
        return
    }
    set ch [open [file join $::land::handoff events] w]
    puts -nonewline $ch $::land::events
    close $ch
}

# The check job runs the code of the branches, so its handoff is no
# proof: it only says that these branches passed on this base. Gives ""
# when each name and hash of ITEMS and BASE has its form, and each tip is
# the tip of origin/land/NAME of the fetch of the publish job, else the
# reason.
proc land::trusted {items base} {
    if {![regexp {^[0-9a-f]{40}$} $base]} {return "a base with no form of a hash"}
    foreach item $items {
        set c [dict get $item commit]
        set b [dict get $item branch]
        if {![regexp {^[0-9a-f]{40}$} $c]} {return "a commit with no form of a hash"}
        if {![regexp {^land/[A-Za-z0-9._/-]+$} $b] || [string match *..* $b]} {return "a branch with no form of land/NAME"}
        if {[dict get $item ref] ne $b} {return "a ref that is not its branch"}
        if {$c in [held]} {return "$b is held at [string range $c 0 9] (tools/land-hold.txt)"}
        if {[catch {git rev-parse -q --verify refs/remotes/origin/$b} tip] || $tip ne $c} {
            return "$b is not at [string range $c 0 9] on origin"
        }
    }
    return ""
}

# The results of the parts in the folder DIR (NAME.PART.land), as one event
# for each branch, with the rows of all its parts:
#
# - Parts of different tips give no event.
# - When a part refused the branch, the event is that refusal. The author
#   gets one comment with each failed check.
# - Else each part of land::partNames must be there with the same main and
#   the same tree. Without one of them there is no event, so nothing lands
#   and nothing is recorded, and the next pass checks the branch again.
proc land::results {dir} {
    set byName [dict create]
    foreach f [lsort [glob -nocomplain -directory $dir *.land]] {
        set ch [open $f]; set text [read $ch]; close $ch
        if {[catch {
            lassign $text part event
            set item [lindex $event 1]
            if {[lindex $event 0] eq "landed"} {set item [lindex $item 0]}
            set name [dict get $item ref]
            set commit [dict get $item commit]
            dict get [lindex $event 2] rows
            if {$part ni [partNames] || [lindex $event 0] ni {landed refused}} {error form}
            if {[lindex $event 0] eq "landed"} {
                dict get [lindex $event 2] base
                dict get [lindex $event 2] tree
                if {![string is integer -strict [lindex $event 4]]} {error form}
            }
        }]} {puts "land: [file tail $f]: not a result"; continue}
        dict set byName $name $part [list $commit $event]
    }
    set out {}
    dict for {name got} $byName {
        if {[llength [lsort -unique [lmap v [dict values $got] {lindex $v 0}]]] > 1} {
            puts "land: $name: the parts checked different tips: nothing lands"
            continue
        }
        set events [lmap v [dict values $got] {lindex $v 1}]
        set refusals [lsearch -all -inline -index 0 $events refused]
        if {[llength $refusals]} {
            set one [lindex $refusals 0]
        } else {
            set miss [lmap p [partNames] {if {[dict exists $got $p]} continue; set p}]
            if {[llength $miss]} {
                puts "land: $name: no result of the part [join $miss {, }]: nothing lands"
                continue
            }
            if {[llength [lsort -unique [lmap e $events {list [dict get [lindex $e 2] base] [dict get [lindex $e 2] tree]}]]] > 1} {
                puts "land: $name: the parts checked different trees: nothing lands"
                continue
            }
            # The jobs ran at the same time: the longest time counts.
            set one [lindex $events 0]
            lset one 4 [tcl::mathfunc::max {*}[lmap e $events {lindex $e 4}]]
        }
        # One row for each check. The build has a row in each part, and a
        # failed one stays.
        set rows [dict create]
        foreach e $events {
            foreach r [dict get [lindex $e 2] rows] {
                if {![dict exists $rows [lindex $r 0]] || [lindex $r 1] eq "fail"} {dict set rows [lindex $r 0] $r}
            }
        }
        set res [dict replace [lindex $one 2] rows [dict values $rows]]
        foreach k {onMain unknown} {
            dict set res $k [lsort -unique [concat {*}[lmap e $events {if {![dict exists [lindex $e 2] $k]} continue; dict get [lindex $e 2] $k}]]]
        }
        lset one 2 $res
        lappend out $one
    }
    return $out
}

# The checks that a full run of the checked-out stack WT on BASE needs and
# that ROWS has no result for. The job with rights asks this with the code
# of main, so a part that ended with no handoff, or a table of parts that
# misses a check, stops the push.
proc land::missing {wt base rows} {
    set have [lmap r $rows {if {[lindex $r 1] ni {ok fail skip}} continue; lindex $r 0}]
    lmap n [plan [split [exec git -C $wt diff --name-only $base HEAD] \n] 0] {if {$n in $have} continue; set n}
}

# The files of BASE..TIP that only a land by hand may change (lockGlobs).
# --no-renames: a workflow with a new name is a workflow deleted and one
# added, and both count. -z: git puts a name with a letter outside of
# ASCII or a quote in quotes, which no glob matches; with -z each name
# comes as it is, ended by a 0.
proc land::locked {base tip} {
    variable lockGlobs
    lmap f [split [git diff -z --name-only --no-renames $base $tip] \0] {
        if {$f eq "" || ![matches $lockGlobs $f]} continue
        set f
    }
}

# -publish DIR: the job with rights. It writes the comments of the
# refused branches, makes the stack that passed again from its own
# fetch, and pushes it to main when main is still its base. When main
# moved, the stack waits for the next pass. Gives 1 when a stack landed.
proc land::publish {hdir} {
    set dir [file join [gitdir] ztk-land]
    file mkdir $dir
    set f [file join $hdir events]
    if {![file exists $f] && ![llength [glob -nocomplain -directory $hdir *.land]]} {puts "land: no handoff"; return 0}
    set events [results $hdir]
    if {[file exists $f]} {set ch [open $f]; lappend events {*}[read $ch]; close $ch}
    git fetch -q origin +refs/heads/main:refs/remotes/origin/main +refs/heads/land/*:refs/remotes/origin/land/*
    set done 0
    foreach e $events {
        switch [lindex $e 0] {
            refused {
                lassign $e - item res why
                set bad [trusted [list $item] [git rev-parse origin/main]]
                if {$bad ne ""} {puts "land: a refusal of the handoff: $bad: no comment"; continue}
                refused $item $res $why
            }
            landed {
                lassign $e - items res mode secs
                set base [dict get $res base]
                set why [trusted $items $base]
                if {$why ne ""} {
                    puts "land: [names $items]: $why: no push"
                    continue
                }
                if {[git rev-parse origin/main] ne $base} {
                    refused [lindex $items 0] [dict replace $res kind rebase] \
                        "bring [dict get [lindex $items 0] ref] onto the newest main [string range [git rev-parse origin/main] 0 9], sign your commits, and push land/ again"
                    continue
                }
                # The stack of the push is the one of this job, from the
                # tips of its own fetch, with the code of main.
                set wt [file join [workRoot] ztk-land]
                if {[catch {prepare $wt $items} got]} {
                    puts "land: [names $items]: no merge here: $got"
                    continue
                }
                if {$mode eq "full"} {
                    set miss [missing $wt $base [dict get $res rows]]
                    if {[llength $miss]} {
                        puts "land: [names $items]: no result of [join $miss {, }]: no push, the next pass checks it again"
                        continue
                    }
                }
                set tree [exec git -C $wt rev-parse HEAD^{tree}]
                if {$tree ne [dict get $res tree]} {
                    # A fixer of the lander (format, generated files) made a
                    # commit in the check job: the author makes it.
                    refused [lindex $items 0] $res "the checked stack has a fix of the lander, such as zig fmt: run it, commit, and push again"
                    continue
                }
                # A commit with no valid signature stops only its own branch:
                # the others go again with the next pass.
                set bad 0
                foreach item $items {
                    if {[catch {unsigned $base [dict get $item commit]} odd]} {incr bad; puts "land: $odd: the next pass"; break}
                    if {[llength $odd]} {incr bad; refused $item $res [unsignedWords $odd]; continue}
                    set odd [unlisted $base [dict get $item commit]]
                    if {[llength $odd]} {incr bad; refused $item $res [unlistedWords $odd]}
                }
                if {$bad} continue
                # The lock, right before the push: this code comes from main,
                # so a branch cannot take it out. A land by hand does not go
                # through -publish.
                set lock [locked $base [dict get [lindex $items 0] commit]]
                if {[llength $lock]} {
                    refused [lindex $items 0] $res "it changes [join [lmap f $lock {string cat `$f`}] {, }]. A change of the guard of the lander (`.github/`, `tools/land.tcl`, `handoff/`, `zig-out/`, `.dev/`, `dev`, `dev.cmd`, `tools/dev.tcl`, `tools/dev/`) lands only by hand, after a read for security"
                    continue
                }
                if {[catch {forward $wt $items $base} sha opts]} {
                    if {[dict get $opts -errorcode] eq {LAND FORWARD}} {
                        refused [lindex $items 0] [dict replace $res kind rebase] $sha
                    } else {
                        puts "land: no push of [names $items]: $sha"
                    }
                    continue
                }
                dict set res sha $sha
                landed $items $res $mode $secs
                set done 1
            }
        }
    }
    return $done
}

# The branches of the full run of a pass. -only fast runs none. The job
# of a workflow (-handoff) checks one branch, never a stack: a stack with
# one bad branch ran for an hour, and was cut in halves that ran again.
# The next pass checks the next branch. A branch that is refused before
# its first check (land::landable) costs a second, so the job goes on to
# the one after it: else such a refusal ended the pass, and no pass came
# after it until a land or the schedule, an hour at times (2026-12-25).
proc land::pickFull {full o} {
    if {[dict get $o only] eq "fast"} {return {}}
    return $full
}

# Lands each branch of the full run, alone. A job of a workflow stops
# after the first branch that had a check.
proc land::fullRun {full o} {
    foreach item [pickFull $full $o] {
        set ::land::early 0
        stack [list $item] $o
        if {$::land::stop} return
        if {$::land::handoff ne "" && !$::land::early} return
    }
}

# Lands the refs: the branches of the fast path as one stack after a
# compile check, then the other refs as one stack with the checks.
proc land::many {refs o} {
    set dir [file join [gitdir] ztk-land]
    set lock [lock $dir [join $refs]]
    try {
        set cache [cacheDir]
        file mkdir $cache
        prune $cache 30
        set items {}
        foreach ref $refs {
            if {[catch {resolve $ref} item]} {puts "land: $ref: $item"; continue}
            lappend items $item
        }
        git fetch -q origin +refs/heads/main:refs/remotes/origin/main
        set main [git rev-parse origin/main]
        set full {}
        set quick {}
        foreach item $items {
            if {[dict get $o full] || ![fast $item $main]} {lappend full $item; continue}
            if {[dict get $o only] ne "full"} {lappend quick $item}
        }
        # One branch at a time: the lander moves main forward to a tip, so a
        # stack does not land as one any more (ztk#2568). The fast lane
        # first, then the full branches.
        foreach item $quick {stack [list $item] $o build}
        fullRun $full $o
    } finally {
        file delete -force $lock
    }
}

# The check of main in the background (-watch): `tools/land.tcl -main
# FROM` builds main and runs the checks of the changes since FROM, the
# last commit of main that passed. A red main writes GITDIR/ztk-land/red,
# and -watch lands nothing while it is there. The next check that passes
# deletes it.
proc land::mainCheck {o} {
    variable root
    set dir [file join [gitdir] ztk-land]
    file mkdir $dir
    set pidf [file join $dir main-check.pid]
    if {[file exists $pidf]} {
        set ch [open $pidf]; set pid [string trim [read $ch]]; close $ch
        if {[alive $pid]} return
    }
    set greenf [file join $dir green]
    set main [git rev-parse origin/main]
    if {![file exists $greenf]} {addLine $greenf $main; return}
    set ch [open $greenf]; set green [lindex [split [string trim [read $ch]] \n] end]; close $ch
    if {$green eq $main} return
    set cmd [list [info nameofexecutable] [file join $root tools land.tcl] -main $green]
    if {[dict get $o wrap] ne ""} {lappend cmd -wrap [dict get $o wrap]}
    set pid [exec {*}$cmd >> [file join $dir main-check.log] 2>@1 &]
    set ch [open $pidf w]; puts $ch $pid; close $ch
    puts "land: check main [string range $main 0 9] (since [string range $green 0 9]) in the background: process $pid"
}

# The checks that a land fixes itself: a failure of format or of a
# generated file is no reason to stop a land. Each fixer is a commit
# message and a shell command in the worktree; $FILES has the files that
# the land changes.
variable land::fixers {
    repo     {"Format with zig fmt, and add the copyright lines"
              {printf '%s\n' $FILES | grep -E '[.](zig|zon)$' | while read -r f; do [ -f "$f" ] && zig fmt "$f"; done; tclsh tools/land.tcl -copyright $FILES}}
    buckets  {"Write the open buckets of the Tk suite again"
              {tclsh tools/tksuite-bucket.tcl -o docs/dev/tksuite-open.tsv > /dev/null}}
}

# Fixes the failed checks of `failed` that have a fixer, with one commit
# for each. Gives the names of the fixed checks.
proc land::autoFix {wt base failed} {
    variable fixers
    set files [split [exec git -C $wt diff --name-only $base HEAD] \n]
    set done {}
    foreach n $failed {
        if {![dict exists $fixers $n]} continue
        lassign [dict get $fixers $n] message command
        if {[catch {exec env FILES=[join $files " "] sh -c "cd '$wt' && $command" 2>@1} out]} {
            puts "land: the fixer of $n failed: [lindex [split $out \n] end]"
            continue
        }
        if {[exec git -C $wt status --porcelain --untracked-files=no] eq ""} continue
        # Only the name of the check goes on: the author makes the commit.
        exec git -C $wt checkout -q -- .
        puts "land: a tool repairs $n: $message"
        lappend done $n
    }
    return $done
}

# The fixer of the copyright line: in each file with an SPDX line of
# BSD-2-Clause and no copyright line, it adds "Copyright (c) 2026 Jeremy
# Collins" before the SPDX line, with the comment prefix of that line.
proc land::copyrightFix {files} {
    foreach f $files {
        if {![file isfile $f]} continue
        set ch [open $f]; set text [read $ch]; close $ch
        if {[string first "Copyright (c)" $text] >= 0} continue
        if {![regexp -indices -line {^(.*)SPDX-License-Identifier: BSD-2-Clause} $text all prefix]} continue
        set at [lindex $all 0]
        set pre [string range $text {*}$prefix]
        set text "[string range $text 0 $at-1]${pre}Copyright (c) 2026 Jeremy Collins\n[string range $text $at end]"
        set ch [open $f w]; puts -nonewline $ch $text; close $ch
    }
}

# Stops the check of main in the background, and each process under it.
# The next check starts again from the last green commit.
proc land::stopMainCheck {} {
    set pidf [file join [gitdir] ztk-land main-check.pid]
    if {![file exists $pidf]} return
    set ch [open $pidf]; set pid [string trim [read $ch]]; close $ch
    if {[alive $pid]} {
        set all [list $pid]
        for {set i 0} {$i < [llength $all]} {incr i} {
            catch {lappend all {*}[exec pgrep -P [lindex $all $i]]}
        }
        foreach p $all {catch {exec kill -TERM $p}}
        puts "land: a land waits: stop the check of main (process $pid)"
    }
    file delete $pidf
}

proc land::checkMain {from o} {
    set dir [file join [gitdir] ztk-land]
    set wt [file join [workRoot] ztk-land-check]
    set logs [file join $dir logs-check]
    git fetch -q origin +refs/heads/main:refs/remotes/origin/main
    set main [git rev-parse origin/main]
    puts "land: check main [string range $main 0 9] since [string range $from 0 9] at [clock format [clock seconds] -format %H:%M]"
    try {
        if {[file exists $wt]} {catch {git worktree remove --force $wt}; file delete -force $wt}
        git worktree add -q --detach $wt $main
        linkCache $wt [cacheDir]
        file delete -force $logs
        file mkdir $logs
        set names [plan [split [git diff --name-only $from $main] \n] 0]
        set rows [runChecks $wt $names [dict get $o wrap] $logs]
    } finally {
        catch {git worktree remove --force $wt}
        file delete -force $wt
        catch {git worktree prune}
    }
    set failed [lmap r $rows {if {[lindex $r 1] ne "fail"} continue; lindex $r 0}]
    set onMain {}
    if {[llength $failed]} {
        # A check that failed at FROM too is not a new break.
        set onMain [dict keys [dict filter [onMain $dir $from $failed [dict get $o wrap]] value fail]]
    }
    set bad [lmap n $failed {if {$n in $onMain} continue; set n}]
    set red [file join $dir red]
    if {![llength $bad]} {
        addLine [file join $dir green] $main
        file delete $red
        puts "land: main [string range $main 0 9] is green"
        return
    }
    if {![file exists $red]} {
        tell $dir [issues [gitdir] $from $main] "Main is red at [string range $main 0 9] after the lands since [string range $from 0 9] ([join $bad {, }]). The lander stops until a fix lands with `tools/land.tcl REF`.\n\n[table $rows $onMain]" 0
    }
    set ch [open $red w]; puts $ch "$main [join $bad]"; close $ch
    puts "land: main [string range $main 0 9] is red: [join $bad {, }]"
}

# The tips that do not land: the hashes of tools/land-hold.txt of
# origin/main, the file of main and not the one of a branch.
proc land::held {} {
    if {[catch {git show origin/main:tools/land-hold.txt} text]} {return {}}
    set out {}
    foreach line [split $text \n] {
        if {[regexp {^([0-9a-f]{40})\s} $line -> sha]} {lappend out $sha}
    }
    return $out
}

# The branches of a pass of -watch, oldest first: each NAME of the lines
# "NAME SHA" whose SHA is not in the list FAILED of the failed lands.
proc land::todo {lines failed} {
    set todo {}
    foreach {name sha} [split $lines " \n"] {
        if {$name eq "" || $sha in $failed} continue
        # A tip that main has already has nothing to land: an old branch
        # that nobody deleted. It gets no pass and no entry in failed, and
        # -waiting does not name it (ztk#2601).
        if {![catch {git merge-base --is-ancestor $sha origin/main}]} continue
        lappend todo $name
    }
    return $todo
}

# The branches land/NAME that wait for their authors: a tip in the file
# failed that tools/land-hold.txt does not hold and main does not have
# (a train of the lead can bring it to main). Gives a list of {NAME SHA WHY}, oldest
# first; WHY is the newest reason of the file why for the tip, else "".
# A pass skips such a tip with no word, so the workflow Land goes red on
# this list (-waiting).
proc land::waiting {} {
    set dir [file join [gitdir] ztk-land]
    set failed {}
    if {[file exists [file join $dir failed]]} {set ch [open [file join $dir failed]]; set failed [split [read $ch] \n]; close $ch}
    set why [dict create]
    if {[file exists [file join $dir why]]} {
        set ch [open [file join $dir why]]
        foreach l [split [read $ch] \n] {if {[regexp {^([0-9a-f]{40}) (.*)$} $l -> c w]} {dict set why $c $w}}
        close $ch
    }
    set hold [held]
    set out {}
    set lines [git for-each-ref --sort=committerdate {--format=%(refname:lstrip=3) %(objectname)} refs/remotes/origin/land]
    foreach {name sha} [split $lines " \n"] {
        if {$name eq "" || $sha ni $failed || $sha in $hold} continue
        if {![catch {git merge-base --is-ancestor $sha origin/main}]} continue
        lappend out [list $name $sha [expr {[dict exists $why $sha] ? [dict get $why $sha] : ""}]]
    }
    return $out
}

proc land::main {argv} {
    if {[lindex $argv 0] eq "-counts"} {exit [counts {*}[lrange $argv 1 2]]}
    if {[lindex $argv 0] eq "-copyright"} {copyrightFix [lrange $argv 1 end]; return}
    # The branches that wait for their authors, one line each: exit code 1
    # when there is one (the last job of the workflow Land).
    if {[lindex $argv 0] eq "-waiting"} {
        git fetch -q --prune origin +refs/heads/land/*:refs/remotes/origin/land/* +refs/heads/main:refs/remotes/origin/main
        set w [waiting]
        foreach x $w {
            lassign $x name sha why
            puts "$name [string range $sha 0 9]: [expr {$why eq "" ? "refused: see the comment on the commit or its issue" : $why}]"
        }
        exit [expr {[llength $w] > 0}]
    }
    if {[lindex $argv 0] eq "-why"} {
        set file [lindex $argv 1]
        set why [areasOf $file]
        if {[dict size $why] == 0} {puts "$file selects no area (quiet)"}
        dict for {a r} $why {puts [format "%-9s %s" $a $r]}
        puts "checks: [plan [list $file] 0]"
        return
    }
    set o [dict create dry 0 full 0 tksuite 0 keep 0 wrap "" tries 3 watch 0 once 0 every 60 main "" handoff "" publish "" only "" limit 0 part ""]
    set refs {}
    for {set i 0} {$i < [llength $argv]} {incr i} {
        set a [lindex $argv $i]
        if {[string index $a 0] ne "-"} {lappend refs $a; continue}
        set a [string range $a 1 end]
        if {$a in {dry full tksuite keep watch once}} {dict set o $a 1
        } elseif {$a in {wrap tries every main handoff publish only limit part}} {dict set o $a [lindex $argv [incr i]]
        } else {puts stderr "land: no option -$a"; exit 2}
    }
    if {[dict get $o only] ni {"" fast full}} {puts stderr "land: -only fast or -only full"; exit 2}
    if {![string is integer -strict [dict get $o limit]]} {puts stderr "land: -limit MINUTES"; exit 2}
    set ::land::part [dict get $o part]
    if {$::land::part ne "" && $::land::part ni [partNames]} {puts stderr "land: -part [join [partNames] |]"; exit 2}
    if {$::land::part ne "" && [dict get $o handoff] eq ""} {puts stderr "land: -part needs -handoff: only -publish knows if each part passed"; exit 2}
    # The part gets a new empty Zig cache, also when the job sets one.
    if {$::land::part ne ""} {
        file mkdir [file dirname [cacheDir]]
        set fresh [cacheDir]-$::land::part-[clock seconds]-[pid]
        set ::env(ZTK_ZIG_CACHE) $fresh
        set ::env(ZIG_LOCAL_CACHE_DIR) $fresh
    }
    if {[dict get $o once]} {dict set o watch 1}
    if {[dict get $o publish] ne ""} {publish [dict get $o publish]; return}
    if {[dict get $o handoff] ne ""} {
        set ::land::handoff [file normalize [dict get $o handoff]]
        file mkdir $::land::handoff
        set ::land::quiet 1
    }
    # A dry run comments on no issue, records no failure, and writes no
    # line of the record of the lander builds.
    set ::land::quiet [dict get $o dry]
    if {[dict get $o main] ne ""} {checkMain [dict get $o main] $o; return}
    if {![dict get $o watch]} {
        # tools/land.tcl -dry with no ref checks the current branch, as
        # the lander would: the author runs it before a push of land/NAME.
        if {![llength $refs] && [dict get $o dry]} {set refs [list [git rev-parse HEAD]]}
        if {![llength $refs]} {
            puts stderr "use: tclsh tools/land.tcl REF... ?-dry? ?-full? ?-tksuite? ?-wrap CMD? ?-tries N? ?-keep? | -watch ?-every S? ?-once ?-handoff DIR?? ?-only fast|full? ?-limit MIN? ?-part NAME? | -publish DIR | -why FILE | -waiting"
            exit 2
        }
        # A land or a dry run that fails, or a branch that does not merge
        # on main, exits with 1, so a script can gate a push on the code.
        set ::land::bad 0
        if {[catch {many $refs $o} err]} {puts stderr "land: $err"; exit 1}
        if {$::land::bad} {exit 1}
        return
    }
    set dir [file join [gitdir] ztk-land]
    set failedFile [file join $dir failed]
    set redFile [file join $dir red]
    puts "land: watch origin for branches land/NAME, each [dict get $o every] s"
    set said ""
    while 1 {
        if {[catch {git fetch -q --prune origin +refs/heads/land/*:refs/remotes/origin/land/* +refs/heads/main:refs/remotes/origin/main} err]} {
            puts "land: fetch failed: $err"
        }
        set failed {}
        if {[file exists $failedFile]} {set ch [open $failedFile]; set failed [split [read $ch] \n]; close $ch}
        set lines [git for-each-ref --sort=committerdate {--format=%(refname:lstrip=3) %(objectname)} refs/remotes/origin/land]
        set todo [todo $lines [concat $failed [held]]]
        # One pass (-once) lands the branches that wait and ends, as a job
        # of CI does. It starts no check of main in the background: the
        # job ends before it, and the workflow Main check of the push
        # checks main.
        if {[dict get $o once]} {
            if {[file exists $redFile]} {
                set ch [open $redFile]; set red [string trim [read $ch]]; close $ch
                puts "land: main is red ($red): no land until a fix lands with tools/land.tcl REF"
                return
            }
            if {![llength $todo]} {puts "land: no branch land/NAME waits"; return}
            set ::land::bad 0
            if {[catch {many $todo $o} err]} {puts "land: [join $todo {, }]: $err"; exit 1}
            if {$::land::handoff ne ""} {writeHandoff; return}
            if {$::land::bad} {exit 1}
            return
        }
        # The check of main runs only when no land waits: a land stops it,
        # so that it never holds a build slot that a land needs.
        if {![dict get $o dry]} {
            if {[llength $todo]} {stopMainCheck} else {mainCheck $o}
        }
        if {[file exists $redFile]} {
            set ch [open $redFile]; set red [string trim [read $ch]]; close $ch
            if {$red ne $said} {puts "land: main is red ($red): no land until a fix lands with tools/land.tcl REF"; set said $red}
            after [expr {[dict get $o every] * 1000}]
            continue
        }
        if {[llength $todo] && [catch {many $todo $o} err]} {puts "land: [join $todo {, }]: $err"}
        after [expr {[dict get $o every] * 1000}]
    }
}

if {[info exists ::argv0] && [file normalize $::argv0] eq [file normalize [info script]]} {land::main $argv}
