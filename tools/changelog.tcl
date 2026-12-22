# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Reads the changelog entries of changes/ (one file for each pull request,
# changes/README.md), in the order of their issue numbers.
#
#   tclsh tools/changelog.tcl
#       prints the entries
#   tclsh tools/changelog.tcl --release VERSION
#       makes the section "## vVERSION (DATE)" of CHANGELOG.md from the
#       section "## Unreleased" and the entries, and moves their files
#       into changes/VERSION/, the folder of the tag. An empty section
#       "## Unreleased" stays at the top: the docs site needs it.
#   tclsh tools/changelog.tcl --self-test
#       checks the text of a release with small changelogs
#
# The entries of a release stay in the folder of its tag, such as
# changes/1.0.0-beta.13/, so the files of each release stay together.

set root [file dirname [file dirname [file normalize [info script]]]]

proc readfile {path} {
    set f [open $path rb]
    fconfigure $f -encoding utf-8
    set d [read $f]
    close $f
    return $d
}

# The text of each entry file, in the order of the number at the start of
# its name, then of its name. Returns {path text} pairs.
proc entries {root} {
    set rows {}
    foreach p [glob -nocomplain -directory [file join $root changes] *.md] {
        set n [file tail $p]
        if {$n eq "README.md"} continue
        if {[regexp {^(\d+)} $n - num]} {
            scan $num %d num
        } else {
            set num [expr {1 << 30}]
        }
        lappend rows [list $num $n $p]
    }
    set out {}
    foreach r [lsort -integer -index 0 [lsort -index 1 $rows]] {
        set text [string trim [regsub -all -line {^<!--[ ]*area:[^>]*-->\n?} [readfile [lindex $r 2]] {}]]
        if {$text ne ""} {lappend out [list [lindex $r 2] $text]}
    }
    return $out
}

# CHANGELOG.md with the entries at the end of the list of its section
# "## Unreleased".
proc with_entries {changelog texts} {
    set head "## Unreleased\n"
    set i [string first $head $changelog]
    if {$i < 0} {
        # After a release, the section of the last release is the first
        # one: the new section goes before it.
        set i [string first "\n## " $changelog]
        set i [expr {$i < 0 ? [string length $changelog] : $i + 1}]
        set changelog "[string range $changelog 0 $i-1]$head\n[string range $changelog $i end]"
    }
    set j [string first "\n## " $changelog [expr {$i + [string length $head]}]]
    set end [expr {$j < 0 ? [string length $changelog] : $j + 1}]
    set body [string trimright [string range $changelog [expr {$i + [string length $head]}] $end-1] "\n"]
    set add [join $texts "\n"]
    if {[string trim $body] ne ""} {
        set body "$body\n$add\n\n"
    } else {
        set body "\n$add\n\n"
    }
    return [string range $changelog 0 $i-1]$head$body[string range $changelog $end end]
}

# CHANGELOG.md after the release VERSION of DATE: an empty section
# "## Unreleased", then the section of the release with its entries.
proc released {changelog texts version date} {
    set head "## Unreleased\n"
    set new [with_entries $changelog $texts]
    set i [string first $head $new]
    return "[string range $new 0 $i-1]$head\n## v$version ($date)\n[string range $new [expr {$i + [string length $head]}] end]"
}

proc self_test {} {
    set rest "## v1.0.0-beta.1 (2026-01-01)\n\n- old\n"
    set want "# Changelog\n\n## Unreleased\n\n## v1.0.0-beta.2 (2026-02-02)\n\n%s\n$rest"
    set failed 0
    foreach {name log texts body} [list \
        "an empty section" "# Changelog\n\n## Unreleased\n\n$rest" {{- a} {- b}} "- a\n- b\n" \
        "a section with text" "# Changelog\n\n## Unreleased\n\n- first\n\n$rest" {{- a}} "- first\n- a\n" \
        "no section" "# Changelog\n\n$rest" {{- a}} "- a\n"] {
        set got [released $log $texts 1.0.0-beta.2 2026-02-02]
        if {$got ne [format $want $body]} {
            puts stderr "changelog: the self-test \"$name\" gives:\n$got"
            set failed 1
        }
    }
    if {!$failed} {puts "changelog: the self-test passes"}
    return $failed
}

if {$argv eq "--self-test"} {exit [self_test]}
set found [entries $root]
if {[lindex $argv 0] eq "--release" && [llength $argv] == 2} {
    set version [lindex $argv 1]
    if {![regexp {^\d+\.\d+\.\d+(-[a-z]+\.\d+)?$} $version]} {
        puts stderr "changelog: \"$version\" is not a version, such as 1.0.0-beta.13"
        exit 1
    }
    set dir [file join $root changes $version]
    if {[file exists $dir]} {
        puts stderr "changelog: $dir exists: the release $version has its entries"
        exit 1
    }
    set path [file join $root CHANGELOG.md]
    set texts {}
    foreach e $found {lappend texts [lindex $e 1]}
    set new [released [readfile $path] $texts $version [clock format [clock seconds] -format %Y-%m-%d -gmt 1]]
    set f [open $path wb]
    fconfigure $f -encoding utf-8
    puts -nonewline $f $new
    close $f
    file mkdir $dir
    foreach e $found {file rename [lindex $e 0] [file join $dir [file tail [lindex $e 0]]]}
    puts "changelog: [llength $found] entries in CHANGELOG.md and in changes/$version/"
} elseif {[llength $argv]} {
    puts stderr "usage: tools/changelog.tcl ?--release VERSION | --self-test?"
    exit 1
} else {
    foreach e $found {puts [lindex $e 1]}
}
