# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Selects the jobs of ci.yml from the changed files of a pull request or
# a push. It runs in tclsh 8.6 or later, and in ztcl.
#
#   tclsh tools/ci-paths.tcl select ?-full? ?-pr? ?-github FILE? < files
#   tclsh tools/ci-paths.tcl graph
#   tclsh tools/ci-paths.tcl reach ROOT.zig
#
# Each job of the table jobs lists its Zig roots and its globs. The paths
# of a job are the globs and each file that a root reaches through
# @import and @embedFile. The tool reads these lines from the source: it
# needs no build. A named import (@import("ztcl")) resolves through the
# table named.
#
# The rules, in this order:
# 1. A deep file selects each job: a file of deep, or a Zig file that
#    more than deepShare of the roots reach (the core of the interpreter).
# 2. A file in the paths of a job selects that job.
# 3. A file outside each job and outside quiet selects each job, so that
#    a missing path makes CI run more, never less.
#
# The output has one line for each job: "run" with the file that selected
# it, or "skip". With -github, the tool also writes NAME=true or
# NAME=false for each job to FILE, in the format of $GITHUB_OUTPUT. With
# -full, each job runs (the schedule and a full run by hand). With -pr,
# only the quick gates of a pull request can run. Without -pr, a gate
# with pr_only skips.

namespace eval ci {
    variable root [file dirname [file dirname [file normalize [info script]]]]

    # The named modules of build.zig. The module ztcl comes from the
    # package of build.zig.zon, so a new version of it is a change of a
    # deep file.
    variable named {
        ztk src/ztk.zig
        raster src/render/raster/raster.zig
    }

    # The files that select each job.
    variable deep {
        build.zig build.zig.zon .github/workflows/** .github/actions/**
        tools/ci-paths.tcl
    }

    # A Zig file that more than this share of the roots reach is deep.
    variable deepShare 0.6

    # Files that select no job: text for people, and files of other
    # workflows.
    variable quiet {
        LICENSE licenses/** .github/ISSUE_TEMPLATE/**
        .github/DISCUSSION_TEMPLATE/** docs/dev/** ci/** bench/** skills/**
        tools/release-* tools/modmap.* .gitignore .gitattributes AGENTS.md
        PROCESS.md WRITING.md DISCUSSIONS.md
    }

    # The site and the pages of the commands.
    variable docs {
        docs/** *.md changes/** tools/changelog.tcl examples/** assets/**
        tools/site.tcl tools/site-prepare.tcl tools/site-check.tcl tools/site-a11y.tcl tools/check-commands.tcl
        tools/doc-style.py tools/pictures.py
        tools/samples.tcl tools/site*.tcl
        tools/game-shots.tcl tools/ref* tools/shots.sh tests/top/fixture.jsonl
        tools/api-gen/coverage.tcl
    }

    variable web {web/** npm/** tests/web* tests/browser*.mjs tools/web* tools/wasm*}

    # The gates of ci.yml: each gate has its jobs, its Zig roots, and its
    # globs. pr marks the quick gates that a pull request runs; a pull
    # request skips the other gates, which run on a push to main and on
    # the schedule. pr_only marks a gate that a push to main skips,
    # because a bigger job of main tests the same.
    variable jobs [list \
        quick [dict create jobs "Quick check (build, unit tests)" pr 1 pr_only 1 \
            roots {src/main.zig src/ztk.zig} globs {src/** tests/** tools/*.zig}] \
        docs [dict create jobs "Docs build" pr 1 roots src/main.zig globs $docs] \
        test [dict create jobs "Test (Linux)" roots {src/main.zig src/ztk.zig} \
            globs {src/** tests/** tools/*.sh tools/*.py tools/*.tcl examples/** assets/** docs/cli.md}] \
        test_arm [dict create jobs "Test (Linux AArch64)" roots src/main.zig \
            globs {src/platform/** src/render/** tests/elf/** tests/elf*.sh}] \
        pixel_macos [dict create jobs "Pixels (macOS look)" roots src/main.zig \
            globs {src/style/** src/render/** tools/native-ref/** tests/golden/**}] \
        ios [dict create jobs "Test (iOS Simulator)" roots {src/libztk.zig src/libztk_tk.zig} \
            globs {src/platform/** tests/ios/** tests/ios-* packaging/**}] \
        cross [dict create jobs "Bundle (each target)" \
            roots {src/main.zig src/libztk.zig src/android_main.zig} \
            globs {src/** packaging/** tests/bundle-* tools/runtimes-* tools/runtime-sign.zig tools/pe-imports.tcl}] \
        bindings [dict create jobs "Bindings (Go, Rust)" roots {src/libztk.zig src/api.zig} \
            globs {bindings/** src/api/** tools/api-gen/** examples/polyglot/** tests/polyglot.sh}] \
        wasm [dict create jobs "WebAssembly" roots src/web.zig \
            globs [concat $web tools/wasm-tk-gen.py]] \
    ]
}

# The regular expression of a glob: * is a run of any characters but /,
# ? is one character but /, ** is any run, and **/ is any run of folders.
proc ci::globRe {pattern} {
    set out ^
    set i 0
    set n [string length $pattern]
    while {$i < $n} {
        if {[string range $pattern $i [expr {$i + 2}]] eq "**/"} {
            append out {(?:.*/)?}
            incr i 3
            continue
        }
        if {[string range $pattern $i [expr {$i + 1}]] eq "**"} {
            append out {.*}
            incr i 2
            continue
        }
        set c [string index $pattern $i]
        switch -- $c {
            * {append out {[^/]*}}
            ? {append out {[^/]}}
            default {
                if {[string is alnum $c]} {append out $c} else {append out \\$c}
            }
        }
        incr i
    }
    return $out\$
}

proc ci::matches {patterns f} {
    foreach p $patterns {
        if {[regexp -- [globRe $p] $f]} {return 1}
    }
    return 0
}

# The path of a/b/../c, as os.path.normpath gives it.
proc ci::normpath {path} {
    set out {}
    foreach part [split $path /] {
        if {$part eq "" || $part eq "."} continue
        if {$part eq ".." && [llength $out] && [lindex $out end] ne ".."} {
            set out [lrange $out 0 end-1]
        } else {
            lappend out $part
        }
    }
    return [join $out /]
}

# The files that one file names in @import and @embedFile.
proc ci::deps {path} {
    variable depsOf
    variable root
    variable named
    if {[info exists depsOf($path)]} {return $depsOf($path)}
    set out {}
    if {[catch {
        set fh [open [file join $root $path]]
        fconfigure $fh -encoding utf-8
        set text [read $fh]
        close $fh
    }]} {
        set depsOf($path) {}
        return {}
    }
    set base [file dirname $path]
    if {$base eq "."} {set base ""}
    foreach {- name} [regexp -all -inline {@(?:import|embedFile)\("([^"]+)"\)} $text] {
        if {[dict exists $named $name]} {
            lappend out [dict get $named $name]
        } elseif {[string first / $name] >= 0 || [string first . $name] >= 0} {
            set p [normpath [expr {$base eq "" ? $name : "$base/$name"}]]
            if {[file isfile [file join $root $p]]} {lappend out $p}
        }
    }
    set depsOf($path) $out
    return $out
}

# The set of files that a root reaches, as a dict with each file as a key.
proc ci::reach {r} {
    variable reachOf
    if {[info exists reachOf($r)]} {return $reachOf($r)}
    set seen [dict create]
    set todo [list $r]
    while {[llength $todo]} {
        set f [lindex $todo end]
        set todo [lrange $todo 0 end-1]
        if {[dict exists $seen $f]} continue
        dict set seen $f 1
        if {[string match *.zig $f]} {lappend todo {*}[deps $f]}
    }
    set reachOf($r) $seen
    return $seen
}

proc ci::allRoots {} {
    variable jobs
    set roots {}
    dict for {- job} $jobs {
        foreach r [dict get $job roots] {
            if {$r ni $roots} {lappend roots $r}
        }
    }
    return $roots
}

proc ci::deepFiles {} {
    variable deepShare
    set roots [allRoots]
    set count [dict create]
    foreach r $roots {
        foreach f [dict keys [reach $r]] {dict incr count $f}
    }
    set out [dict create]
    dict for {f n} $count {
        if {$n > $deepShare * [llength $roots]} {dict set out $f 1}
    }
    return $out
}

# A dict of the selected jobs: the name of each job and the file that
# selected it.
proc ci::select {files full} {
    variable jobs
    variable deep
    variable quiet
    set why [dict create]
    if {$full} {
        foreach name [dict keys $jobs] {dict set why $name "full run"}
        return $why
    }
    set deepSet [deepFiles]
    set paths [dict create]
    dict for {name job} $jobs {
        set of [dict create]
        foreach r [dict get $job roots] {set of [dict merge $of [reach $r]]}
        dict set paths $name $of
    }
    foreach f $files {
        if {[matches $deep $f] || [dict exists $deepSet $f]} {
            foreach name [dict keys $jobs] {
                if {![dict exists $why $name]} {dict set why $name "$f (deep)"}
            }
            continue
        }
        set hit 0
        dict for {name job} $jobs {
            if {[dict exists [dict get $paths $name] $f] || [matches [dict get $job globs] $f]} {
                if {![dict exists $why $name]} {dict set why $name $f}
                set hit 1
            }
        }
        if {!$hit && ![matches $quiet $f]} {
            foreach name [dict keys $jobs] {
                if {![dict exists $why $name]} {dict set why $name "$f (in no map)"}
            }
        }
    }
    return $why
}

proc ci::main {argv} {
    variable jobs
    variable deepShare
    set cmd [lindex $argv 0]
    if {$cmd eq "graph"} {
        set roots [allRoots]
        foreach r $roots {puts [format "%5d %s" [dict size [reach $r]] $r]}
        set d [lsort [dict keys [deepFiles]]]
        puts "deep: [llength $d] files reached by more than [expr {round($deepShare * 100)}]% of [llength $roots] roots"
        foreach f $d {puts "  $f"}
        return 0
    }
    if {$cmd eq "reach" && [llength $argv] == 2} {
        foreach f [lsort [dict keys [reach [lindex $argv 1]]]] {puts $f}
        return 0
    }
    if {$cmd ne "select"} {
        puts stderr "usage: tools/ci-paths.tcl select ?-full? ?-pr? ?-github FILE? < files | graph | reach ROOT.zig"
        return 2
    }
    set full [expr {"-full" in $argv}]
    set pr [expr {"-pr" in $argv}]
    set out ""
    set i [lsearch -exact $argv -github]
    if {$i >= 0} {set out [lindex $argv [expr {$i + 1}]]}
    set files {}
    if {!$full} {
        foreach l [split [read stdin] \n] {
            set l [string trim $l]
            if {$l ne ""} {lappend files $l}
        }
    }
    set why [select $files $full]
    set lines {}
    dict for {name job} $jobs {
        set run [dict exists $why $name]
        if {!$run} {
            set state "skip  (no change in its paths)"
        } elseif {$pr && ![dict exists $job pr]} {
            set run 0
            set state "skip  (main and the schedule only; [dict get $why $name])"
        } elseif {!$pr && !$full && [dict exists $job pr_only]} {
            set run 0
            set state "skip  (pull requests only)"
        } else {
            set state "run   [dict get $why $name]"
        }
        puts [format "%-13s %s   \[%s\]" $name $state [dict get $job jobs]]
        lappend lines "$name=[expr {$run ? "true" : "false"}]"
    }
    if {$out ne ""} {
        set fh [open $out a]
        puts $fh [join $lines \n]
        close $fh
    }
    return 0
}

exit [ci::main $argv]
