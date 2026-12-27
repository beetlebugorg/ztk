# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Runs the unit tests of one part of ztk (ztk#2506). It selects the areas
# of src/tests/areas.txt, runs `zig build test` on them, and prints the
# failed tests by name. It runs in tclsh 8.6 or later.
#
#   tclsh tools/test.tcl                  the areas of the files changed since origin/main
#   tclsh tools/test.tcl menu             an area (or a file, such as src/widgets/menu.zig)
#   tclsh tools/test.tcl menu tearoff     the tests of the area with this text in the name
#   tclsh tools/test.tcl -on REV [AREA] [TEXT]   the new tests on the source of REV
#   tclsh tools/test.tcl -all             each test: the gate of a land
#   tclsh tools/test.tcl -why FILE ...    the area of a file, with no run
#   tclsh tools/test.tcl -list            the areas, with the count of their tests
#   tclsh tools/test.tcl -check           fails for a file with tests and no area, or
#                                         with no import in src/ztk.zig
#
# Options: -n prints the zig command and does not run it. -llvm keeps
# LLVM on x86_64 Linux, where the tool adds -Dtest-fast otherwise. -text
# TEXT gives a text that is also the name of an area.
#
# Exit status: 0 when the tests pass, 1 when a test fails or the tests do
# not compile, 2 when no test ran.
#
# -on REV shows that a new test finds the fault: it checks out REV in a
# temp worktree, copies the changed files of src/tests/ and tests/golden/
# there, and runs only the tests that REV does not have, or the tests with
# TEXT. It prints the error of each one. It exits 0 when each test fails
# there, and 1 when a test passes there or the tests do not compile. A test in
# a `test` block of a source file does not work with -on, because its file
# is the source.
#
# A test build of an area still compiles the code that is not a test. The
# full `zig build test` stays the check before a land (tools/land.tcl).

namespace eval test {
    variable root [file dirname [file dirname [file normalize [info script]]]]
    variable rows {}
    # The lines `also AREA PATH`, as {path area}.
    variable more {}
    # The paths of the lines `indirect PATH`.
    variable indirect {}
    # The changed files that no unit test reads.
    variable quiet {docs/* changes/* .github/* bindings/* examples/* web/* npm/*
        packaging/* skills/* bench/* tools/* ci/* licenses/* .gitignore .gitattributes
        src/tests/areas.txt}
}

proc test::slurp {file} {
    set f [open $file r]
    fconfigure $f -encoding utf-8
    set data [read $f]
    close $f
    return $data
}

# Reads the table of the areas: a list of {path area}.
proc test::load {text} {
    variable more
    variable indirect
    set more {}
    set indirect {}
    set rows {}
    foreach line [split $text \n] {
        if {[string match "#*" $line]} continue
        set words [regexp -all -inline {\S+} $line]
        if {[lindex $words 0] eq "also"} {
            foreach p [lrange $words 2 end] { lappend more [list $p [lindex $words 1]] }
            continue
        }
        if {[lindex $words 0] eq "indirect"} {
            lappend indirect {*}[lrange $words 1 end]
            continue
        }
        foreach p [lrange $words 1 end] { lappend rows [list $p [lindex $words 0]] }
    }
    return $rows
}

# True when a path of the table fits a file: the file, or a folder with /.
proc test::fits {p file} {
    if {[string index $p end] ne "/"} { return [expr {$p eq $file}] }
    return [expr {[string range $file 0 [string length $p]-1] eq $p}]
}

# The area of a file: the one of the longest path that fits it, or "".
proc test::area {file} {
    variable rows
    set best ""
    set area ""
    foreach row $rows {
        lassign $row p a
        if {[fits $p $file] && [string length $p] > [string length $best]} { set best $p; set area $a }
    }
    return $area
}

proc test::areas {} {
    variable rows
    set out {}
    foreach row $rows { lappend out [lindex $row 1] }
    return [lsort -unique $out]
}

# The Zig files of src/, as paths from the root of the repo.
proc test::sources {} {
    variable root
    set out {}
    set todo [list src]
    while {[llength $todo]} {
        set todo [lassign $todo dir]
        foreach d [glob -nocomplain -tails -directory $root -types d $dir/*] { lappend todo $d }
        foreach f [glob -nocomplain -tails -directory $root -types f $dir/*.zig] { lappend out $f }
    }
    return [lsort $out]
}

# The names of the tests of a Zig text.
proc test::names {text} {
    set out {}
    foreach {- name} [regexp -all -inline -line {^ *test "((?:[^"\\]|\\.)*)"} $text] {
        lappend out [string map [list {\"} \" {\\} \\] $name]
    }
    return $out
}

# The start of the names of the tests of a file, as the compiler has them.
proc test::prefix {file} {
    regsub {^src/(render/raster/)?} $file {} name
    return [string map {/ .} [file rootname $name]].test.
}

# The areas of a changed file: "all" for each test, and none for a file
# that no unit test reads. A golden picture has the areas of the files that
# name it, or all when its test makes the name.
proc test::areasOfChange {file} {
    variable quiet
    variable root
    variable more
    set out {}
    foreach row $more {
        if {[fits [lindex $row 0] $file]} { lappend out [lindex $row 1] }
    }
    if {![string match *.md $file]} {
        set a [area $file]
        if {$a ne ""} { lappend out $a }
    }
    if {"all" in $out} { return all }
    if {[llength $out]} { return [lsort -unique $out] }
    if {[string match *.md $file]} { return {} }
    if {[string match tests/golden/* $file]} {
        regsub {(@[0-9]+)?\..*$} [file tail $file] {} stem
        foreach f [sources] {
            if {[regexp "\"$stem\[\"@\\x7b\]" [slurp $root/$f]]} { lappend out [area $f] }
        }
        return [expr {[llength $out] ? [lsort -unique $out] : "all"}]
    }
    foreach q [concat $quiet tests/*] { if {[string match $q $file]} { return {} } }
    return all
}

proc test::git {args} {
    variable root
    return [exec git -C $root {*}$args 2>@1]
}

# The files that differ between a commit and the working tree.
proc test::changed {rev args} {
    set out [split [git diff --name-only $rev -- {*}$args] \n]
    lappend out {*}[split [git ls-files --others --exclude-standard -- {*}$args] \n]
    return [lsort -unique [lsearch -all -inline -not -exact $out ""]]
}

# The tests of some areas with a text in the name, as filters.
proc test::matching {areas text} {
    variable root
    set out {}
    foreach f [sources] {
        if {[area $f] ni $areas} continue
        foreach n [names [slurp $root/$f]] {
            if {[string first $text $n] >= 0} { lappend out [prefix $f]$n }
        }
    }
    return $out
}

proc test::die {msg} {
    puts stderr "test: $msg"
    exit 2
}

# The options of zig for the host: the shared cache of the worktrees, and
# no LLVM on x86_64 Linux. The tests of Vulkan need LLVM.
proc test::hostArgs {dir areas llvm} {
    global env tcl_platform
    set out {}
    set cache [expr {[info exists env(ZTK_ZIG_CACHE)] && $env(ZTK_ZIG_CACHE) ne "" ? $env(ZTK_ZIG_CACHE) : [file join $env(HOME) Projects .cache ztk-zig]}]
    set own [file join $dir .zig-cache]
    if {[file isdirectory $cache] && !([file exists $own] && [file type $own] eq "link")} {
        lappend out --cache-dir $cache
    }
    if {!$llvm && "render" ni $areas && $tcl_platform(os) eq "Linux" && $tcl_platform(machine) in {x86_64 amd64}} {
        lappend out -Dtest-fast
    }
    return $out
}

# Runs zig in a folder, under the memory cap of AGENTS.md. Gives the exit
# status and the output.
proc test::run {dir words} {
    variable root
    set old [pwd]
    cd $dir
    set f [open |[list [info nameofexecutable] $root/tools/zig-capped.tcl {*}$words 2>@1] r]
    cd $old
    # Tcl 9 stops at a byte that is not UTF-8 without this profile.
    catch {fconfigure $f -profile replace}
    set out [read $f]
    set status 0
    if {[catch {close $f} - opts]} {
        set code [dict get $opts -errorcode]
        set status [expr {[lindex $code 0] eq "CHILDSTATUS" ? [lindex $code 2] : 1}]
    }
    return [list $status $out]
}

proc test::shown {words} {
    set out {}
    foreach w $words { lappend out [expr {[regexp {[^A-Za-z0-9_./=,:+@~-]} $w] ? "'[string map {' '\\''} $w]'" : $w}] }
    return [join $out]
}

# Prints the failed tests, or the first errors of the compiler, and the
# line of the summary. The full output goes to a log file. Gives the exit
# status.
proc test::report {status out what log} {
    writeLog $log $out
    set failed [failures $out]
    if {[llength $failed]} {
        puts "FAIL: $what: [llength $failed] tests"
        foreach n $failed { puts "  $n" }
    } elseif {$status} {
        puts "FAIL: $what: the run ended with no failed test (a compile error, or a crash)"
        foreach l [lrange [errors $out] 0 9] { puts "  $l" }
    }
    set sum [lsearch -inline [split $out \n] "Build Summary:*"]
    if {$status} {
        puts "$sum\nlog: $log"
        return 1
    }
    # The summary has no count of tests when no test ran.
    if {![regexp {([0-9]+)/[0-9]+ tests passed} $sum -> n] || $n == 0} {
        puts "NO TEST RAN: $what: the tests are for another system, or all skipped\nlog: $log"
        return 2
    }
    puts "PASS: $what: $sum"
    return 0
}

proc test::writeLog {log out} {
    set f [open $log w]
    fconfigure $f -encoding utf-8
    puts $f $out
    close $f
}

# The names of the failed tests: the build runner writes
# error: 'NAME' failed: ..., and for a crash or a leak a like line.
proc test::failures {out} {
    set names {}
    foreach l [split $out \n] {
        if {[regexp {^error: '(.*)' (failed|errored|leaked|logged|terminated|stopped|timed out|exited)} $l -> n]} {
            if {$n ni $names} { lappend names $n }
        }
    }
    return $names
}

proc test::errors {out} {
    return [lsearch -all -inline -regexp [split $out \n] {(^|: )(error|panic|killed): }]
}

# The faults of the table: a file with tests and no area, a path that is
# gone, a name after `also` that is no area, a file that src/ztk.zig does
# not import in a `test` block (or in a line `indirect`), and a test inside
# a struct, whose name has more than the path of the file before `.test.`.
proc test::check {} {
    variable root
    variable rows
    variable more
    variable indirect
    set bad {}
    set seen {}
    foreach row $more {
        lassign $row p a
        if {![file exists $root/$p]} { lappend bad "src/tests/areas.txt: $p does not exist" }
        if {$a ne "all" && $a ni [areas]} { lappend bad "src/tests/areas.txt: also $a: no such area" }
    }
    foreach row $rows {
        lassign $row p a
        if {![file exists $root/$p]} { lappend bad "src/tests/areas.txt: $p does not exist" }
        if {[lsearch -exact $seen $p] >= 0} { lappend bad "src/tests/areas.txt: $p is there two times" }
        lappend seen $p
    }
    foreach p $indirect {
        if {![file exists $root/$p]} { lappend bad "src/tests/areas.txt: $p does not exist" }
    }
    # The imports of the test block: `_ = @import("X")`, or `_ = NAME` of a
    # `pub const NAME = ... @import("X")` at the top of the file.
    set zig [slurp $root/src/ztk.zig]
    set used {}
    foreach {- x} [regexp -all -inline {_ = @import\("([^"]+)"\)} $zig] { lappend used src/$x }
    foreach {- name rest} [regexp -all -inline -line {^(?:pub )?const (\w+) = (.*@import\(".*)$} $zig] {
        if {![regexp "\\m_ = $name;" $zig]} continue
        foreach {- x} [regexp -all -inline {@import\("([^"]+\.zig)"\)} $rest] { lappend used src/$x }
    }
    foreach f [sources] {
        set text [slurp $root/$f]
        if {![regexp -line {^ *test ("|\{)} $text]} continue
        if {[area $f] eq ""} {
            lappend bad "$f has tests and no area: add it to a line of src/tests/areas.txt"
        }
        if {[regexp -line {^ +test "([^"]*)"} $text -> n]} {
            lappend bad "$f: move the test \"$n\" out of its struct: no area has it"
        }
        if {$f in $used || $f eq "src/ztk.zig"} continue
        set skip 0
        foreach p $indirect { if {[fits $p $f]} { set skip 1 } }
        if {!$skip} {
            lappend bad "$f: its tests can stay out: add `_ = @import(\"[string range $f 4 end]\");` to the test block of src/ztk.zig"
        }
    }
    return $bad
}

# Runs the new tests on the source of an older commit.
proc test::onRev {rev words llvm dry} {
    variable root
    if {[catch {git rev-parse --verify --quiet $rev^{commit}} sha]} { die "no commit $rev" }
    lassign [select $words] areas text
    set all {}
    set zigs {}
    set want {}
    set wide {}
    foreach f [changed $sha src/tests] {
        if {![file exists $root/$f]} continue
        lappend all $f
        if {[file extension $f] ne ".zig"} continue
        if {[llength $areas] && [area $f] ni $areas} continue
        set old {}
        if {![catch {git show $sha:$f} data]} { set old [names $data] }
        foreach n [names [slurp $root/$f]] {
            if {$text ne "" ? [string first $text $n] >= 0 : $n ni $old} {
                lappend want [prefix $f]$n
                lappend wide [area $f]
                lappend zigs $f
            }
        }
    }
    if {![llength $want]} {
        die "no new test in the changed files of src/tests/ since $rev[expr {$text eq "" ? ": give a TEXT to run a changed test" : " has \"$text\""}]"
    }
    set dir [file join [file normalize [git rev-parse --absolute-git-dir]] test-on]
    # A run that was killed can leave the folder, or its entry in git.
    catch {git worktree remove -f -f $dir}
    file delete -force $dir
    git worktree prune
    git worktree add --quiet --detach $dir $sha
    try {
        # A test file that is new or changed can use new source, so only the
        # files of the wanted tests go there, with the data files.
        set files [lsort -unique $zigs]
        foreach f $all { if {[file extension $f] ne ".zig"} { lappend files $f } }
        for {set i 0} {$i < [llength $files]} {incr i} {
            set f [lindex $files $i]
            if {[file extension $f] ne ".zig"} continue
            foreach {- x} [regexp -all -inline {@import\("([a-z0-9_]+\.zig)"\)} [slurp $root/$f]] {
                if {![file exists $dir/src/tests/$x] && "src/tests/$x" ni $files} { lappend files src/tests/$x }
            }
        }
        foreach f [concat $files [changed $sha tests/golden]] {
            if {![file exists $root/$f] || $f eq "src/tests/areas.txt"} continue
            file mkdir [file dirname $dir/$f]
            file copy -force $root/$f $dir/$f
        }
        # The root of REV does not import a new test file.
        set zig [slurp $dir/src/ztk.zig]
        set more ""
        foreach f $files {
            if {[file extension $f] ne ".zig"} continue
            set imp "@import(\"[string range $f 4 end]\")"
            if {[string first $imp $zig] < 0} { append more "test {\n    _ = $imp;\n}\n" }
        }
        if {$more ne ""} {
            set ch [open $dir/src/ztk.zig a]
            puts -nonewline $ch \n$more
            close $ch
        }
        # A build.zig from before ztk#2506 has one -Dtest-filter: make it a
        # list. It has no -Dtest-fast.
        set text [slurp $dir/build.zig]
        set fast [string match {*"test-fast"*} $text]
        if {!$fast} {
            set text [string map {
                {b.option([]const u8, "test-filter"} {b.option([]const []const u8, "test-filter"}
                {if (filter) |f| &.{f} else &.{}} {filter orelse &.{}}
            } $text]
            set ch [open $dir/build.zig w]
            fconfigure $ch -encoding utf-8
            puts -nonewline $ch $text
            close $ch
        }
        set args [hostArgs $dir $wide [expr {$llvm || !$fast}]]
        foreach n $want { lappend args -Dtest-filter=$n }
        set cmd [list zig build test --summary all {*}$args]
        puts "test: [llength $want] tests on the source of $rev"
        if {$dry} { puts [shown $cmd]; return 0 }
        lassign [run $dir $cmd] status out
    } finally {
        catch {git worktree remove --force $dir}
    }
    set log [logFile]
    writeLog $log $out
    if {!$status && ![regexp {[1-9][0-9]*/[0-9]+ tests passed} $out]} {
        die "no test ran: the tests are for another system, or all skipped\nlog: $log"
    }
    set failed [failures $out]
    foreach n $want {
        puts "[expr {$n in $failed ? "fails there" : "NO FAILURE"}]: $n"
    }
    if {$status} {
        set show 0
        foreach l [split $out \n] {
            if {[regexp {error: |panic: |^expected|^actual|^found|/src/tests/} $l] && [incr show] <= 40} { puts "  [string map [list $dir/ {}] $l]" }
        }
    }
    puts "log: $log"
    if {$status && ![llength $failed]} { puts "FAIL: the tests do not compile on $rev, or the program ended early" }
    foreach n $want { if {$n ni $failed} { return 1 } }
    return 0
}

proc test::logFile {} {
    return [file join [git rev-parse --absolute-git-dir] test.log]
}

# The areas and the text of the words of a command line: areas and files
# first, then one text.
proc test::select {words} {
    set areas {}
    while {[llength $words]} {
        set w [lindex $words 0]
        if {$w in [areas]} {
            lappend areas $w
        } elseif {[string match */* $w] && [area $w] ne ""} {
            lappend areas [area $w]
        } else break
        set words [lrange $words 1 end]
    }
    if {[llength $words] > 1} { die "\"[lindex $words 0]\" is not an area (tclsh tools/test.tcl -list)" }
    return [list [lsort -unique $areas] [lindex $words 0]]
}

proc test::selfTest {} {
    variable rows
    variable more
    variable indirect
    set keep [list $rows $more $indirect]
    set rows [load "# a comment\nttk src/ttk/ src/tests/ttk.zig\ntree src/ttk/treeview.zig\nmenu src/widgets/menu.zig\nalso ttk src/widgets/menu.zig\nalso all tools/gen/\n"]
    set bad 0
    foreach {got want} [list \
        [area src/ttk/style.zig] ttk [area src/ttk/treeview.zig] tree \
        [area src/widgets/menu.zig] menu [area src/new.zig] {} \
        [areasOfChange docs/a.md] {} [areasOfChange src/ttk/README.md] {} \
        [areasOfChange src/new.zig] all [areasOfChange build.zig] all \
        [areasOfChange src/widgets/menu.zig] {menu ttk} [areasOfChange tools/gen/a.zig] all \
        [prefix src/tests/menu.zig] tests.menu.test. [prefix src/render/raster/prim.zig] prim.test. \
        [names "test \"a: b\" {}\n  test \"c \\\"d\\\"\" {}\ntest {}\n"] {{a: b} {c "d"}} \
        [select {menu src/ttk/style.zig tearoff}] {{menu ttk} tearoff} \
        [failures "x\nerror: 'tests.menu.test.a: it's b' failed: \nerror: 'tests.menu.test.a: it's b' failed:"] [list "tests.menu.test.a: it's b"] \
        [shown {zig {-Dtest-filter=a b}}] {zig '-Dtest-filter=a b'}] {
        if {$got ne $want} { puts stderr "self-test: \"$got\" is not \"$want\""; set bad 1 }
    }
    lassign $keep rows more indirect
    if {$bad} { return 1 }
    puts "test: the self-test passes"
    return 0
}

proc test::main {argv} {
    variable root
    variable rows
    set rows [load [slurp $root/src/tests/areas.txt]]
    set llvm 0
    set dry 0
    set given ""
    set mode run
    set words {}
    while {[llength $argv]} {
        set argv [lassign $argv a]
        switch -- $a {
            -n { set dry 1 }
            -llvm { set llvm 1 }
            -text { set argv [lassign $argv given] }
            -on { set mode on; set argv [lassign $argv rev]; if {$rev eq ""} { die "-on needs a commit" } }
            -all - -why - -list - -check { set mode [string range $a 1 end] }
            --self-test { return [selfTest] }
            -h - -help - --help {
                foreach l [split [slurp $root/tools/test.tcl] \n] {
                    if {![string match "#*" $l]} break
                    puts [string range $l 2 end]
                }
                return 0
            }
            default {
                if {[string match -* $a]} { die "unknown option $a (--help)" }
                lappend words $a
            }
        }
    }
    switch $mode {
        why {
            foreach f $words {
                puts "$f: [whyText [areasOfChange $f]]"
            }
            return 0
        }
        list {
            set n {}
            foreach f [sources] { dict incr n [area $f] [llength [names [slurp $root/$f]]] }
            foreach a [areas] { puts [format "%-10s %4d" $a [dict get $n $a]] }
            return 0
        }
        check {
            set bad [check]
            foreach l $bad { puts stderr "error: $l" }
            if {![llength $bad]} { puts "test: each test has one area" }
            return [expr {[llength $bad] > 0}]
        }
        on { return [onRev $rev $words $llvm $dry] }
    }
    set text ""
    if {$mode eq "all"} {
        set areas all
    } elseif {[llength $words] || $given ne ""} {
        lassign [select $words] areas text
        if {![llength $areas]} { set areas [areas] }
    } else {
        set areas {}
        foreach f [changed [git merge-base origin/main HEAD]] {
            set a [areasOfChange $f]
            if {![llength $a]} continue
            puts "$f: [whyText $a]"
            lappend areas {*}$a
        }
        set areas [lsort -unique $areas]
        if {![llength $areas]} { puts "test: no changed file has a unit test"; return 0 }
    }
    if {$given ne ""} { set text $given }
    if {"all" in $areas} { set areas all }
    set args [hostArgs $root $areas [expr {$llvm || "all" in $areas}]]
    set what [join $areas ,]
    if {$text ne ""} {
        set tests [matching $areas $text]
        if {![llength $tests]} { die "no test of $what has \"$text\" in its name" }
        foreach n $tests { lappend args -Dtest-filter=$n }
        set what "[llength $tests] tests with \"$text\""
    } elseif {"all" ni $areas} {
        lappend args -Dtest-area=[join $areas ,]
    }
    set cmd [list zig build test --summary all {*}$args]
    puts "test: [shown $cmd]"
    if {$dry} { return 0 }
    flush stdout
    lassign [run $root $cmd] status out
    return [report $status $out $what [logFile]]
}

proc test::whyText {areas} {
    if {![llength $areas]} { return "no unit test reads it" }
    if {$areas eq "all"} { return "each test" }
    return [join $areas {, }]
}

# A fault of the tool or of git is no failed test.
if {[catch {test::main $argv} rc]} { test::die $rc }
exit $rc
