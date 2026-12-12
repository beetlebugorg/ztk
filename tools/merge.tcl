# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The only merge path of a pull request of ztk (AGENTS.md). It checks the
# pull request on the newest main, and merges it only when each check
# passes. It runs in tclsh 8.6 or later, and in ztcl.
#
#   tclsh tools/merge.tcl N            check and merge the pull request N
#   tclsh tools/merge.tcl N -dry       check only: no push, merge, or comment
#   tclsh tools/merge.tcl N -tksuite   also run the Tk suite (about 15 min)
#   tclsh tools/merge.tcl -why FILE    the areas of a file, and the checks
#
# Options: -wrap CMD runs each check under CMD, such as a slot for
# builds. -tries N is the most runs of the checks when main moves
# (default 3). -keep keeps the worktree.
#
# The steps:
#
# 1. Take the lock of the repo: the file GITDIR/ztk-merge/lock, where
#    GITDIR is the common git folder of each worktree. A second merge on
#    the same machine waits. A lock of a process that is gone is stale.
# 2. Fetch main and the head of the pull request, and rebase the head on
#    origin/main in the temp worktree GITDIR/ztk-merge/wt-N. A conflict
#    or a merge commit stops the merge.
# 3. Find the areas of the changed files (the table areas below), and
#    run the checks of each area, in the order of the table checks. The
#    build, the unit tests, and check-repo run always. The Zig cache is
#    GITDIR/ztk-merge/cache, so the next merge builds only what changed.
#    A check that fails runs on main too, at the same commit. When each
#    failed check fails on main too, the merge goes on, and the comment
#    names those checks. GITDIR/ztk-merge/main-SHA.tsv keeps the states
#    of main, so a check runs at most once for each commit of main.
# 4. Fetch main again. When main moved during the checks, go back to
#    step 2 (at most -tries times).
# 5. Push the rebased branch with --force-with-lease, and merge it with
#    `gh pr merge N --rebase --match-head-commit SHA`.
# 6. Post one comment on the pull request: each check with its state and
#    its time. A failed run posts its comment too, and merges nothing.
#
# The rules of the areas, in this order:
#
# 1. A deep file selects each area: the build, the workflows, this tool.
# 2. A quiet file selects no area: text for people and plans.
# 3. A file in the globs of an area selects that area.
# 4. A file in no glob selects each area, so a path that the table
#    forgets makes more checks run, never fewer.

namespace eval merge {
    variable root [file dirname [file dirname [file normalize [info script]]]]
    variable ztk zig-out/bin/ztk
    variable deep {build.zig build.zig.zon .github/workflows/** .github/actions/** tools/merge.tcl}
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
        buckets    {{} {tclsh tools/tksuite-bucket.tcl --self-test && tclsh tools/tksuite-bucket.tcl -o .merge-open.tsv > /dev/null && diff docs/dev/tksuite-open.tsv .merge-open.tsv; r=$?; rm -f .merge-open.tsv; exit $r}}
        site       {{} {zig build wasm && rm -rf .merge-site && zig-out/bin/ztk --headless --allow interp,exec,file,channels,event,package,clock tools/site.tcl .merge-site && zig-out/bin/ztk --headless --allow file,channels,exec tools/site-check.tcl .merge-site; r=$?; rm -rf .merge-site; exit $r}}
        tksuite    {{} {[ -d .tk-src/core-8-6-16 ] || tclsh tools/fetch-tk.tcl; tclsh tools/tksuite.tcl -j 8 -o .merge-files.tsv > /dev/null && tclsh tools/merge.tcl -counts docs/dev/tksuite-files.tsv .merge-files.tsv; r=$?; rm -f .merge-files.tsv; exit $r}}
    }
    variable always {build unit repo}
}

# The regular expression of a glob: * and ? stay in one folder, ** goes
# across folders, and **/ also matches no folder.
proc merge::globRe {g} {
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

proc merge::matches {globs file} {
    foreach g $globs {if {[regexp -- [globRe $g] $file]} {return 1}}
    return 0
}

# The areas that one file selects, as a dict: area -> the reason.
proc merge::areasOf {file} {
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
proc merge::plan {files tksuite} {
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
proc merge::counts {base got} {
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
proc merge::shq {word} {
    return '[string map {' '\''} $word]'
}

proc merge::git {args} {
    variable root
    exec git -C $root {*}$args
}

proc merge::alive {pid} {
    if {![string is integer -strict $pid]} {return 0}
    if {$::tcl_platform(platform) eq "windows"} {
        return [expr {![catch {exec tasklist /FI "PID eq $pid" /NH} out] && [string match "*$pid*" $out]}]
    }
    expr {![catch {exec kill -0 $pid}]}
}

# Takes the lock of the repo, and waits while another merge holds it.
proc merge::lock {dir pr} {
    file mkdir $dir
    set lock [file join $dir lock]
    set said 0
    while {[catch {open $lock {WRONLY CREAT EXCL}} ch]} {
        set who ""
        catch {set f [open $lock]; set who [string trim [read $f]]; close $f}
        lassign $who pid host
        if {$host eq [info hostname] && ![alive $pid]} {
            puts "merge: the lock of process $pid is stale: take it"
            file delete -force $lock
            continue
        }
        if {!$said} {puts "merge: wait for the merge that holds the lock: $who"; set said 1}
        after 15000
    }
    puts $ch "[pid] [info hostname] $pr [clock format [clock seconds] -format %H:%M:%S]"
    close $ch
    return $lock
}

# Makes the worktree at the head of the pull request, rebased on
# origin/main. Gives the commit of main.
proc merge::prepare {wt ref} {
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
proc merge::runChecks {wt names wrap logs} {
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
# GITDIR/ztk-merge/main-BASE.tsv keeps the states, so each check runs at
# most once for each commit of main.
proc merge::onMain {dir base names wrap} {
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
        puts "merge: run [join $todo {, }] on main [string range $base 0 9]"
        set wt [file join $dir wt-main]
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

# Links the Zig cache of the merges into a worktree: a link where the
# host allows one, else the variable of Zig.
proc merge::linkCache {wt cache} {
    if {[catch {file link -symbolic [file join $wt .zig-cache] $cache}]} {
        set ::env(ZIG_LOCAL_CACHE_DIR) $cache
        file mkdir [file join $wt .zig-cache]
    }
}

proc merge::comment {pr result base tries secs rows onMain} {
    set text "`tclsh tools/merge.tcl $pr`: **$result**, on main [string range $base 0 9], in [expr {$secs / 60}] min [expr {$secs % 60}] s"
    if {$tries > 1} {append text " ($tries runs: main moved)"}
    append text "\n\n| Check | State | Time | Note |\n|---|---|---|---|\n"
    foreach r $rows {
        lassign $r n state s note
        if {$n in $onMain} {set state "fail, on main too"}
        append text "| $n | $state | $s s | [string map {| /} $note] |\n"
    }
    if {[llength $onMain]} {
        append text "\nThese checks fail on main too, so they do not stop the merge: [join $onMain {, }].\n"
    }
    return $text
}

proc merge::main {argv} {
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
    set pr [lindex $argv 0]
    if {![string is integer -strict $pr]} {
        puts stderr "use: tclsh tools/merge.tcl N ?-dry? ?-tksuite? ?-wrap CMD? ?-tries N? ?-keep? | -why FILE"
        exit 2
    }
    set o [dict create dry 0 tksuite 0 keep 0 wrap "" tries 3]
    for {set i 1} {$i < [llength $argv]} {incr i} {
        set a [string range [lindex $argv $i] 1 end]
        if {$a in {dry tksuite keep}} {dict set o $a 1
        } elseif {$a in {wrap tries}} {dict set o $a [lindex $argv [incr i]]
        } else {puts stderr "merge: no option -$a"; exit 2}
    }
    dict with o {}
    set jq {[.state, .headRefName, .headRefOid, .baseRefName, .isCrossRepository] | @tsv}
    if {[catch {exec gh pr view $pr --json state,headRefName,headRefOid,baseRefName,isCrossRepository --jq $jq} line]} {
        puts stderr "merge: no PR $pr: [lindex [split $line \n] 0]"
        exit 1
    }
    lassign [split $line \t] state head oid basename cross
    if {$state ne "OPEN" || $basename ne "main" || $cross eq "true"} {
        puts stderr "merge: PR $pr is $state, to $basename, from a fork: $cross. Merge only an open PR of this repo to main."
        exit 1
    }
    set dir [file join [file normalize [file join $root [git rev-parse --git-common-dir]]] ztk-merge]
    set lock [lock $dir $pr]
    set wt [file join $dir wt-$pr]
    set logs [file join $dir logs-$pr]
    set start [clock seconds]
    set code 1
    try {
        set cache [file join $dir cache]
        if {[file isdirectory $cache] && ![catch {exec du -sm $cache} du] && [lindex $du 0] > 16384} {
            puts "merge: the Zig cache has [lindex $du 0] MB: delete it"
            file delete -force $cache
        }
        file mkdir $cache
        set ref refs/ztk-merge/$pr
        for {set try 1} {$try <= $tries} {incr try} {
            git fetch -q origin +refs/heads/$head:$ref
            set got [git rev-parse $ref]
            if {$got ne $oid} {error "the head of PR $pr moved: run again"}
            set base [prepare $wt $ref]
            linkCache $wt $cache
            set files [split [exec git -C $wt diff --name-only $base HEAD] \n]
            set names [plan $files $tksuite]
            puts "merge: PR $pr ($head) on main [string range $base 0 9], run $try: [join $names {, }]"
            file delete -force $logs
            file mkdir $logs
            set rows [runChecks $wt $names $wrap $logs]
            set failed [lmap r $rows {if {[lindex $r 1] ne "fail"} continue; lindex $r 0}]
            set code [expr {[llength $failed] > 0}]
            # A check that fails on main too does not stop the merge.
            set onMain {}
            if {$code} {
                set onMain [dict keys [dict filter [onMain $dir $base $failed $wrap] value fail]]
                if {[llength $onMain] == [llength $failed]} {set code 0}
            }
            git fetch -q origin +refs/heads/main:refs/remotes/origin/main
            if {$code || [git rev-parse origin/main] eq $base} break
            puts "merge: main moved during the checks: rebase and check again"
        }
        set sha [exec git -C $wt rev-parse HEAD]
        if {$code} {
            set result failed
        } elseif {[git rev-parse origin/main] ne $base} {
            set result "not merged: main moved in each of $tries runs"
            set code 1
        } elseif {$dry} {
            set result "passed (-dry: no merge)"
        } else {
            exec git -C $wt push -q --force-with-lease=refs/heads/$head:$oid origin HEAD:refs/heads/$head 2>@stderr
            exec gh pr merge $pr --rebase --match-head-commit $sha >@stdout 2>@stderr
            set result merged
        }
        set text [comment $pr $result $base [expr {min($try, $tries)}] [expr {[clock seconds] - $start}] $rows $onMain]
        if {$dry} {
            puts \n$text
        } else {
            set f [file join $dir comment-$pr.md]
            set ch [open $f w]
            puts -nonewline $ch $text
            close $ch
            exec gh pr comment $pr --body-file $f >@stdout 2>@stderr
            file delete $f
        }
        puts "merge: PR $pr $result in [expr {([clock seconds] - $start) / 60}] min (logs: $logs)"
    } finally {
        if {!$keep && [file exists $wt]} {
            catch {git worktree remove --force $wt}
            file delete -force $wt
            catch {git worktree prune}
        }
        catch {git update-ref -d refs/ztk-merge/$pr}
        file delete -force $lock
    }
    exit $code
}

merge::main $argv
