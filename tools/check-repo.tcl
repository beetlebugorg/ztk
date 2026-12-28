# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Fails when a tracked file or a file name has a local path or the name
# of an AI model or vendor. The name list is base64, so that this script
# does not match its own pattern. The words of the harness command of
# `code` are allowed, also in base64: its name, its files, its program,
# its config folder, and its hosts. The allowed words are in lowercase,
# and the lines go to lowercase before the check. The script also checks
# that the version is the same in build.zig.zon, CHANGELOG.md, and the
# home page, that the first section of CHANGELOG.md is "Unreleased", and
# that each unit test has an area (tools/test.tcl -check).
# Use: tclsh tools/check-repo.tcl
# Exit status: 0 when the repository passes, 1 when it does not.

cd [file dirname [file dirname [file normalize [info script]]]]

set names [binary decode base64 {Y2xhdWRlfGFudGhyb3BpY3xmYWJsZXxvcHVzfHNvbm5ldHxoYWlrdXxvcGVuYWl8Y2hhdGdwdHxncHQtP1swLTldfGdlbWluaXxjb3BpbG90fGNvZGV4fGxsYW1hfG1pc3RyYWx8ZGVlcHNlZWt8cXdlbnxncm9r}]
set allowed [binary decode base64 {enRjbDo6Y29kZTo6Y2xhdWRlfHp0azo6Y2xhdWRlfGNvZGVbIF8tXWNsYXVkZXxjbGF1ZGVbIC1dY29kZXxjbGF1ZGUtYXJnfGBjbGF1ZGVgfCJjbGF1ZGUifH4vXC5jbGF1ZGV8Y2xhdWRlX2NvbmZpZ19kaXJ8KGFwaVwufFwqXC4pPyhhbnRocm9waWN8Y2xhdWRlKVwuKGNvbXxhaSl8XC5jbGF1ZGUvfHRvb2xzL2NsYXVkZS98Y2xhdWRlX3Byb2plY3RfZGlyfGNsYXVkZS1zZXNzaW9u}]
set paths {/(home|Users)/[A-Za-z0-9_.-]+|[A-Za-z]:\\Users\\}
set rc 0

# The output of a command as lines. The bytes stay as they are.
proc lines {args} {
    set ch [open |$args r]
    fconfigure $ch -translation binary
    set data [read $ch]
    catch {close $ch}
    set out {}
    foreach l [split $data \n] {
        if {$l ne ""} {lappend out $l}
    }
    return $out
}

proc lower {s} {
    return [string map {A a B b C c D d E e F f G g H h I i J j K k L l M m
        N n O o P p Q q R r S s T t U u V v W w X x Y y Z z} $s]
}

fconfigure stdout -translation binary
fconfigure stderr -translation binary

# The AI names of a list of lines: the lines go to lowercase, the allowed
# words go out, and the lines that still have a name stay.
proc named {list} {
    global names allowed
    set out {}
    foreach l $list {
        set l [regsub -all -- $allowed [lower $l] {}]
        if {[regexp -nocase -- "\\y($names)\\y" $l]} {lappend out $l}
    }
    return $out
}

set hits [lines git grep -nIE $paths]
if {[llength $hits]} {
    puts [join $hits \n]
    puts stderr "error: a tracked file has a local path"
    set rc 1
}
# The data files of Unicode (assets/unicode/) stay as Unicode gives them,
# and some names of characters there are also names of AI models.
# The check of the AI names skips them.
set hits [named [lines git grep -nIiE "\\b($names)\\b" -- . {:(exclude)assets/unicode/*}]]
if {[llength $hits]} {
    puts [join $hits \n]
    puts stderr "error: a tracked file names an AI model or vendor"
    set rc 1
}
set hits [named [lines git ls-files]]
if {[llength $hits]} {
    puts [join $hits \n]
    puts stderr "error: a file name has an AI model or vendor"
    set rc 1
}

# The version is the same in three places: build.zig.zon, the newest
# entry of CHANGELOG.md, and the home page. A release builds from the
# first one, so a stale value there stops the release after its tag.
proc first {file pattern} {
    set ch [open $file r]
    set data [read $ch]
    close $ch
    if {[regexp -line -- $pattern $data -> v]} {return $v}
    return ""
}
set zon [first build.zig.zon {^    \.version = "(.*)",$}]
set log [first CHANGELOG.md {^## v([0-9][^ ]*).*}]
set home [first docs/site/index.html {.*<p class="facts">([0-9][^ ]*) .*}]
if {$zon eq "" || $zon ne $log || $zon ne $home} {
    puts stderr "error: the versions differ: build.zig.zon \"$zon\", CHANGELOG.md \"$log\", the home page \"$home\""
    set rc 1
}
# Each unit test has an area and an import (src/tests/areas.txt).
if {[catch {exec [info nameofexecutable] tools/test.tcl -check 2>@1} out]} {
    puts stderr $out
    set rc 1
}
# The docs site puts the entries of changes/ into the first section.
if {[first CHANGELOG.md {^## (.*)$}] ne "Unreleased"} {
    puts stderr "error: the first section of CHANGELOG.md is not \"## Unreleased\": put an empty one back above the last release"
    set rc 1
}
# docs/sdks.md names each file of a release: the list at the top of
# .github/workflows/release.yml, with each {A,B} part as each choice.
# A file of one target of many is on the page with TARGET in its name.
set names {}
set on 0
set ch [open .github/workflows/release.yml r]
set yml [read $ch]
close $ch
foreach line [split $yml \n] {
    if {[string match "# The files of a release*" $line]} { set on 1; continue }
    if {!$on} continue
    if {![regexp {^#   (\S+)} $line -> name] || $name eq "SHA256SUMS"} break
    set todo [list $name]
    while {[llength $todo]} {
        set todo [lassign $todo n]
        if {[regexp {^(.*?)\{([^\}]*)\}(.*)$} $n -> a choices b]} {
            foreach c [split $choices ,] { lappend todo $a$c$b }
        } else {
            lappend names $n
        }
    }
}
set ch [open docs/sdks.md r]
fconfigure $ch -encoding utf-8
set kits [read $ch]
close $ch
set missing {}
foreach n $names {
    foreach {pat row} {
        ztk-runtime-* ztk-runtime-VERSION-TARGET.gz
        *.symbols.tar.gz ztk-VERSION-TARGET.symbols.tar.gz
        libztk-*.tar.gz libztk-VERSION-TARGET.tar.gz
    } {
        if {[string match $pat $n]} { set n $row; break }
    }
    if {[string first $n $kits] < 0} { lappend missing $n }
}
if {![llength $names]} {
    puts stderr "error: release.yml has no list of the files of a release"
    set rc 1
} elseif {[llength $missing]} {
    puts stderr "error: docs/sdks.md has no row for [join [lsort -unique $missing] {, }]"
    set rc 1
}
# A README of src/ names files in code spans. Each name that ends in
# .zig is a file: it exists next to the README, under src/, or as the
# end of a tracked path. Generated files (prim_lanes), patterns with
# NAME or *, and a suffix such as _off.zig are not names.
set tracked [lines git ls-files]
set stale {}
foreach readme [lsearch -all -inline -glob $tracked src/*README.md] {
    set ch [open $readme r]
    fconfigure $ch -encoding utf-8
    set text [read $ch]
    close $ch
    foreach {- name} [regexp -all -inline {`([^`\s]+\.zig)`} $text] {
        if {[regexp {[*]|NAME|^_|prim_lanes} $name]} continue
        set ok 0
        foreach c [list [file join [file dirname $readme] $name] [file join src $name]] {
            set rel [string range [file normalize $c] [expr {[string length [pwd]] + 1}] end]
            if {[lsearch -exact $tracked $rel] >= 0} { set ok 1 }
        }
        if {!$ok} { set ok [expr {[lsearch -glob $tracked */$name] >= 0 || [lsearch -exact $tracked $name] >= 0}] }
        if {!$ok} { lappend stale "$readme: $name" }
    }
}
if {[llength $stale]} {
    puts stderr "error: a README of src/ names a file that does not exist: [join $stale {, }]"
    set rc 1
}
# Each call of the sort of Zig makes a copy of about 10 KB for its type and
# its compare function, and ztk had 2 MB of them (ztk#2565). A call of
# base/sort.zig shares one copy.
set sorts {}
foreach f [lsearch -all -inline -glob $tracked src/*.zig] {
    if {[string match src/tests/* $f] || $f eq "src/base/sort.zig"} continue
    set ch [open $f r]
    fconfigure $ch -translation binary
    set n 0
    foreach line [split [read $ch] \n] {
        incr n
        if {[regexp {^\s*//} $line]} continue
        if {[regexp {\mstd\.(mem\.sort|sort\.(block|heap|pdq))\w*\(} $line]} { lappend sorts $f:$n }
    }
    close $ch
}
if {[llength $sorts]} {
    puts stderr "error: the sort of Zig makes 10 KB of code for each call. Use stable of src/base/sort.zig: [join $sorts {, }]"
    set rc 1
}
if {$rc == 0} {
    puts "check-repo: no local path, no restricted name, one version ($zon), and a row of docs/sdks.md for each file of a release"
}
exit $rc
