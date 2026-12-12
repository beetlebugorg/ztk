# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The only way to main of ztk (AGENTS.md). It checks a branch on the
# newest main, and pushes it to main only when each check passes. There
# are no pull requests. It runs in tclsh 8.6 or later, and in ztcl.
#
#   tclsh tools/land.tcl fix-x           land a local branch or commit
#   tclsh tools/land.tcl land/fix-x      land a pushed branch land/NAME
#   tclsh tools/land.tcl -watch          land each pushed branch land/NAME
#   tclsh tools/land.tcl fix-x -dry      check only: no push, no comment
#   tclsh tools/land.tcl fix-x -tksuite  also run the Tk suite (about 15 min)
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
# 2. Fetch main (and the branch land/NAME), and rebase the commits on
#    origin/main in the temp worktree ztk-land of $DEV_WORKTREES, else of
#    /data/fx when the host has it, else beside the main checkout. A
#    conflict or a merge commit stops the land.
# 3. Find the areas of the changed files (the table areas below), and
#    run the checks of each area, in the order of the table checks. The
#    build, the unit tests, and check-repo run always. The .zig-cache of
#    the worktree is a link to the shared cache of the repo,
#    ~/Projects/.cache/ztk-zig ($ZTK_ZIG_CACHE). The lander prunes it when
#    it has more than 30 GB.
# 4. A check that fails runs on main too, at the same commit. When each
#    failed check fails on main too, the land goes on, and the comment
#    names those checks. GITDIR/ztk-land/main-SHA.tsv keeps the states of
#    main, so a check runs at most once for each commit of main.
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
    variable root [file dirname [file dirname [file normalize [info script]]]]
    variable ztk zig-out/bin/ztk
    variable deep {build.zig build.zig.zon .github/workflows/** .github/actions/** tools/land.tcl}
    variable quiet {
        LICENSE licenses/** .github/ISSUE_TEMPLATE/** .github/DISCUSSION_TEMPLATE/**
        docs/dev/** ci/** bench/** skills/** tools/release-* tools/modmap.* .gitignore
        .gitattributes AGENTS.md PROCESS.md WRITING.md DISCUSSIONS.md
    }
    # The files of the quiet paths that a check reads.
    variable loud {docs/dev/tksuite-*.tsv}
    # area -> {globs checks ?skip?}. The checks of an area run when a
    # changed file is in its globs and not in its skip globs.
    variable areas {
        core {
            {src/** tests/** tools/*.zig tools/*.sh tools/*.py tools/*.tcl examples/** assets/**}
            {cli cli-doc refcheck commands api-index api-parity}
        }
        docs {
            {docs/** *.md changes/** examples/** assets/** tools/site* tools/ref* tools/check-commands.tcl
             tools/doc-style.py tools/pictures.py tools/samples.tcl tools/api-index.tcl}
            {cli-doc refcheck commands api-index site}
            {docs/dev/**}
        }
        bindings {
            {bindings/** src/api/** src/api.zig src/libztk.zig src/libztk_tk.zig tools/api-gen/** tools/api-parity*}
            {api-parity bindings}
        }
        web {
            {web/** npm/** tests/web* tests/browser*.mjs tools/web* tools/wasm* src/platform/** src/web.zig}
            {web}
        }
        buckets {
            {tools/tksuite* tools/tktest.tcl docs/dev/tksuite-*.tsv}
            {buckets}
        }
    }
    # name -> {needs command}, in the order of a run. A command is a line
    # of sh in the root of the worktree. A check whose needs are not on
    # the PATH skips, and the comment names it.
    variable checks {
        build      {{} {zig build}}
        unit       {{} {zig build test}}
        repo       {{} {tclsh tools/check-repo.tcl}}
        cli        {{} {sh tests/cli.sh}}
        cli-doc    {{} {sh tools/cli-doc.sh zig-out/bin/ztk | diff - docs/cli.md}}
        refcheck   {{} {sh tools/ref-check.sh}}
        commands   {{} {zig-out/bin/ztk --headless --allow file,channels,exec tools/check-commands.tcl zig-out/bin/ztk}}
        api-index  {{} {sh tests/api-index.sh}}
        api-parity {{} {zig-out/bin/ztk --headless --exit-after-frames 1 --allow file,channels,exec tools/api-parity.tcl check}}
        bindings   {{go cargo} {zig build bindings && git diff --exit-code -- bindings && test -z "$(git status --porcelain -- bindings)" && zig build libztk && L=$PWD/zig-out/lib && (cd bindings/go && PKG_CONFIG_PATH=$L/pkgconfig go test ./...) && (cd bindings/rust && ZTK_LIB_DIR=$L cargo test -q) && zig build widget-examples && zig-out/bin/ztk --headless --allow file,channels,exec,env tools/widget-langs.tcl -strict}}
        web        {{node} {zig build wasm && sh tests/web-bundle.sh && node tests/web-dom.mjs zig-out/web/ztk.js && node tests/web-platform.mjs zig-out/web/ztk.wasm && node tests/web-next.mjs zig-out/web/ztk.wasm && node tests/web-quiet.mjs}}
        buckets    {{} {tclsh tools/tksuite-bucket.tcl --self-test && tclsh tools/tksuite-bucket.tcl -o .land-open.tsv > /dev/null && diff docs/dev/tksuite-open.tsv .land-open.tsv; r=$?; rm -f .land-open.tsv; exit $r}}
        site       {{} {zig build wasm && rm -rf .land-site && zig-out/bin/ztk --headless --allow interp,exec,file,channels,event,package,clock tools/site.tcl .land-site && zig-out/bin/ztk --headless --allow file,channels,exec tools/site-check.tcl .land-site; r=$?; rm -rf .land-site; exit $r}}
        tksuite    {{} {[ -d .tk-src/core-8-6-16 ] || tclsh tools/fetch-tk.tcl; tclsh tools/tksuite.tcl -j 8 -o .land-files.tsv > /dev/null && tclsh tools/land.tcl -counts docs/dev/tksuite-files.tsv .land-files.tsv; r=$?; rm -f .land-files.tsv; exit $r}}
    }
    variable always {build unit repo}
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
    variable quiet
    variable loud
    variable areas
    if {[matches $deep $file]} {return [dict map {a v} $areas {string cat "$file (deep)"}]}
    if {[matches $quiet $file] && ![matches $loud $file]} {return {}}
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

# Fails when the pass count of a file of the Tk suite in `got` is below
# the count of `base` (both in the format of tksuite.tcl -o).
proc land::counts {base got} {
    set want [dict create]
    foreach path [list $base $got] key {want got} {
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

# Makes the worktree at the head of the pull request, rebased on
# origin/main. Gives the commit of main.
proc land::prepare {wt ref} {
    git fetch -q origin +refs/heads/main:refs/remotes/origin/main
    set base [git rev-parse origin/main]
    if {[file exists $wt]} {catch {git worktree remove --force $wt}; file delete -force $wt}
    git worktree prune
    git worktree add -q --detach $wt $ref
    if {[catch {exec git -C $wt rebase -q $base} msg]} {
        catch {exec git -C $wt rebase --abort}
        error "the branch does not rebase on main: rebase it by hand and push it ($msg)"
    }
    if {[exec git -C $wt rev-list --merges $base..HEAD] ne ""} {
        error "the branch has a merge commit: AGENTS.md wants a rebase"
    }
    return $base
}

# Runs the checks in the worktree, one line for each. Gives a list of
# {name state seconds note}.
proc land::runChecks {wt names wrap logs} {
    variable checks
    set out {}
    foreach n $names {
        lassign [dict get $checks $n] needs command
        set miss [lmap p $needs {if {[auto_execok $p] ne ""} continue; set p}]
        if {[llength $miss]} {
            lappend out [list $n skip 0 "no [join $miss {, }] on the PATH"]
            puts [format "skip  %-12s no %s on the PATH" $n [join $miss {, }]]
            continue
        }
        set log [file join $logs $n.log]
        set t0 [clock seconds]
        set code [catch {exec sh -c "cd [shq $wt] && $wrap sh -c [shq $command] > [shq $log] 2>&1"}]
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
        flush stdout
        lappend out [list $n $state $secs $note]
        # A failed build leaves no program for the other checks.
        if {$n eq "build" && $code} break
    }
    return $out
}

# The state of the checks `names` on main at the commit `base`, as a
# dict: name -> ok, fail, skip, or none (no build of main). The file
# GITDIR/ztk-land/main-BASE.tsv keeps the states, so each check runs at
# most once for each commit of main.
proc land::onMain {dir base names wrap} {
    set f [file join $dir main-$base.tsv]
    foreach old [glob -nocomplain -directory $dir main-*.tsv] {
        if {$old ne $f} {file delete $old}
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
        set wt [file join [workRoot] ztk-land-main]
        set logs [file join $dir logs-main]
        try {
            if {[file exists $wt]} {catch {git worktree remove --force $wt}; file delete -force $wt}
            git worktree add -q --detach $wt $base
            linkCache $wt [file join $dir cache]
            file delete -force $logs
            file mkdir $logs
            set run [concat build [lmap n $todo {if {$n eq "build"} continue; set n}]]
            set got [dict create]
            foreach r [runChecks $wt $run $wrap $logs] {dict set got [lindex $r 0] [lindex $r 1]}
            set ch [open $f a]
            foreach n $todo {
                dict set known $n [expr {[dict exists $got $n] ? [dict get $got $n] : "none"}]
                puts $ch "$n [dict get $known $n]"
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
    set dirs [lsort -index 0 -integer [lmap d [glob -nocomplain -directory [file join $cache o] *] {
        list [file mtime $d] $d
    }]]
    foreach entry $dirs {
        if {$total <= $limit * 1024 * 2 / 3} break
        set d [lindex $entry 1]
        if {![catch {exec du -sm $d} m]} {incr total -[lindex $m 0]}
        file delete -force $d
    }
}

# The issues that the commits base..head name: number -> 1 when a commit
# closes it (Closes, Fixes, Resolves #N), else 0.
proc land::issues {wt base head} {
    set out [dict create]
    set text [exec git -C $wt log --format=%B $base..$head]
    foreach {- n} [regexp -all -inline {(?:^|[^\w/&])#(\d+)\M} $text] {
        if {![dict exists $out $n]} {dict set out $n 0}
    }
    foreach {- n} [regexp -all -inline -nocase {\m(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)\s+#(\d+)\M} $text] {
        dict set out $n 1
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
    set f [file join $dir comment.md]
    set ch [open $f w]
    puts -nonewline $ch $text
    close $ch
    dict for {n closes} $issues {
        if {[catch {exec gh issue comment $n --body-file $f} err]} {puts "land: no comment on #$n: $err"}
        if {$close && $closes} {catch {exec gh issue close $n}}
    }
    file delete $f
}

proc land::addLine {path text} {
    set ch [open $path a]
    puts $ch $text
    close $ch
}

# Lands one ref with the options `o`. Gives 1 when it landed.
proc land::one {ref o} {
    variable root
    dict with o {}
    set dir [file join [file normalize [file join $root [git rev-parse --git-common-dir]]] ztk-land]
    set branch ""
    if {[string match land/* $ref]} {
        set branch $ref
        git fetch -q origin +refs/heads/$ref:refs/remotes/origin/$ref
        set commit [git rev-parse refs/remotes/origin/$ref]
    } elseif {[catch {git rev-parse --verify -q $ref^{commit}} commit]} {
        error "no branch or commit $ref"
    }
    set lock [lock $dir "$ref [string range $commit 0 9]"]
    set wt [file join [workRoot] ztk-land]
    set logs [file join $dir logs]
    set start [clock seconds]
    set landed 0
    try {
        set cache [cacheDir]
        file mkdir $cache
        prune $cache 30
        for {set try 1} {$try <= $tries} {incr try} {
            set base [prepare $wt $commit]
            linkCache $wt $cache
            set files [split [exec git -C $wt diff --name-only $base HEAD] \n]
            set names [plan $files $tksuite]
            puts "land: $ref ([string range $commit 0 9]) on main [string range $base 0 9], run $try: [join $names {, }]"
            file delete -force $logs
            file mkdir $logs
            set rows [runChecks $wt $names $wrap $logs]
            set failed [lmap r $rows {if {[lindex $r 1] ne "fail"} continue; lindex $r 0}]
            set code [expr {[llength $failed] > 0}]
            # A check that fails on main too does not stop the land.
            set onMain {}
            if {$code} {
                set onMain [dict keys [dict filter [onMain $dir $base $failed $wrap] value fail]]
                if {[llength $onMain] == [llength $failed]} {set code 0}
            }
            if {$code || $dry} break
            # A fast-forward of main: a push that main refuses means that
            # main moved, so the commits rebase and the checks run again.
            git fetch -q origin +refs/heads/main:refs/remotes/origin/main
            if {[git rev-parse origin/main] eq $base
                    && ![catch {exec git -C $wt push -q origin HEAD:refs/heads/main 2>@1}]} {
                set landed 1
                break
            }
            puts "land: main moved during the checks: rebase and check again"
        }
        set sha [exec git -C $wt rev-parse HEAD]
        set issues [issues $wt $base $sha]
        set secs [expr {[clock seconds] - $start}]
        set table [table $rows $onMain]
        if {$landed} {
            set m [milestone]
            set text "Landed in [string range $sha 0 9][expr {$m eq "" ? "" : ", ships in $m"}]."
            append text "\n\n<details><summary>The checks of `tools/land.tcl` ([expr {$secs / 60}] min)</summary>\n\n$table\n</details>\n"
            tell $dir $issues $text 1
            if {$branch ne ""} {catch {git push -q origin --delete $branch}}
            set result "landed in [string range $sha 0 9]"
        } elseif {$dry} {
            set result [expr {$code ? "failed (-dry)" : "passed (-dry: no push)"}]
            puts \n$table
        } else {
            set why [expr {$code ? "the checks failed" : "main moved in each of $tries runs"}]
            set bad [lmap n $failed {if {$n in $onMain} continue; set n}]
            set text "The land of `$ref` ([string range $commit 0 9]) failed on main [string range $base 0 9]: $why"
            if {[llength $bad]} {append text " ([join $bad {, }])"}
            append text ". The branch stays. Fix it and push it again.\n\n$table"
            tell $dir $issues $text 0
            addLine [file join $dir failed] $commit
            set result "failed: $why"
        }
    } finally {
        if {!$keep} {
            catch {git worktree remove --force $wt}
            file delete -force $wt
            catch {git worktree prune}
        }
        file delete -force $lock
    }
    puts "land: $ref $result in [expr {([clock seconds] - $start) / 60}] min (logs: $logs)"
    return $landed
}

proc land::main {argv} {
    variable root
    if {[lindex $argv 0] eq "-counts"} {exit [counts {*}[lrange $argv 1 2]]}
    if {[lindex $argv 0] eq "-why"} {
        set file [lindex $argv 1]
        set why [areasOf $file]
        if {[dict size $why] == 0} {puts "$file selects no area (quiet)"}
        dict for {a r} $why {puts [format "%-9s %s" $a $r]}
        puts "checks: [plan [list $file] 0]"
        return
    }
    set o [dict create dry 0 tksuite 0 keep 0 wrap "" tries 3 watch 0 every 60]
    set ref ""
    for {set i 0} {$i < [llength $argv]} {incr i} {
        set a [lindex $argv $i]
        if {[string index $a 0] ne "-"} {set ref $a; continue}
        set a [string range $a 1 end]
        if {$a in {dry tksuite keep watch}} {dict set o $a 1
        } elseif {$a in {wrap tries every}} {dict set o $a [lindex $argv [incr i]]
        } else {puts stderr "land: no option -$a"; exit 2}
    }
    if {![dict get $o watch]} {
        if {$ref eq ""} {
            puts stderr "use: tclsh tools/land.tcl REF ?-dry? ?-tksuite? ?-wrap CMD? ?-tries N? ?-keep? | -watch ?-every S? | -why FILE"
            exit 2
        }
        if {[catch {one $ref $o} landed]} {puts stderr "land: $landed"; exit 1}
        exit [expr {!$landed && ![dict get $o dry]}]
    }
    set failedFile [file join [file normalize [file join $root [git rev-parse --git-common-dir]]] ztk-land failed]
    puts "land: watch origin for branches land/NAME, each [dict get $o every] s"
    while 1 {
        if {[catch {git fetch -q --prune origin +refs/heads/land/*:refs/remotes/origin/land/*} err]} {
            puts "land: fetch failed: $err"
        }
        set failed {}
        if {[file exists $failedFile]} {set ch [open $failedFile]; set failed [split [read $ch] \n]; close $ch}
        set refs [git for-each-ref --sort=committerdate {--format=%(refname:lstrip=3) %(objectname)} refs/remotes/origin/land]
        foreach {name sha} [split $refs " \n"] {
            if {$name eq "" || $sha in $failed} continue
            if {[catch {one $name $o} err]} {
                # A conflict or a lost branch: no land again until a new push.
                puts "land: $name: $err"
                file mkdir [file dirname $failedFile]
                addLine $failedFile $sha
            }
        }
        after [expr {[dict get $o every] * 1000}]
    }
}

land::main $argv
