# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Downloads the pinned release archive of each app of tests/apps/pins.txt,
# checks its SHA-256, and unpacks it into .apps-src/NAME. An archive that
# is already unpacked stays. The archives are data: this script runs no
# file of them. It needs curl, sha256sum, tar, unzip, and git.
# Use: tclsh tools/fetch-apps.tcl [name ...]      (no name: all apps)
# Exit status: 1 at the first pin that fails.

set root [file dirname [file dirname [file normalize [info script]]]]
set dest [file join $root .apps-src]
file mkdir $dest

proc sha256 {file} {
    return [lindex [exec sha256sum $file] 0]
}

proc fail {msg dir} {
    puts stderr $msg
    file delete -force $dir
    exit 1
}

set ch [open [file join $root tests apps pins.txt] r]
set pins [split [read $ch] \n]
close $ch
foreach line $pins {
    if {[string match #* $line]} continue
    lassign $line name version url sum
    if {$name eq ""} continue
    if {[llength $argv] > 0 && $name ni $argv} continue
    set dir [file join $dest $name]
    if {[file isfile [file join $dir .done]]} {
        puts $dir
        continue
    }
    file delete -force $dir
    file mkdir $dir
    if {[string match wiki:* $url]} {
        # The code of a block of a page of the wiki. The revision page
        # can answer with a challenge for a browser, so the current
        # page is the second try; its SHA-256 shows a change.
        set page [string range $url 5 end]
        set pos [string last # $page]
        set block [string range $page [expr {$pos + 1}] end]
        set page [string range $page 0 [expr {$pos - 1}]]
        set rev "[string map {/page/ /revision/} $page]?V=$version"
        set html [file join $dest $name.html]
        if {[catch {exec curl -sSfL --retry 3 -o $html $rev 2>/dev/null}]} {
            exec curl -sSfL --retry 5 --retry-all-errors -o $html $page
        }
        set code [file join $dir $name.tcl]
        exec [info nameofexecutable] [file join $root tools wiki-code.tcl] $html $block > $code 2>@ stderr
        file delete $html
        set got [sha256 $code]
        if {$got ne $sum} {
            fail "fetch-apps: $name $version: the code of the page has the SHA-256 $got, not $sum: the page changed after revision $version" $dir
        }
    } elseif {[string match git:* $url]} {
        # A tag of a git repository, checked by its commit.
        set repo [file join $dir $name-$version]
        exec git clone -q --depth 1 --branch $version [string range $url 4 end] $repo 2>@ stderr
        set got [exec git -C $repo rev-parse HEAD]
        if {$got ne $sum} {
            fail "fetch-apps: $name $version: the tag is the commit $got, not $sum" $dir
        }
    } else {
        set file [file join $dest $name.archive]
        exec curl -sSfL --retry 5 --retry-all-errors -o $file $url
        set got [sha256 $file]
        if {$got ne $sum} {
            file delete $file
            puts stderr "fetch-apps: $name $version: the SHA-256 is $got, not $sum"
            exit 1
        }
        if {[string match *.zip $url]} {
            exec unzip -q $file -d $dir
        } elseif {[string match *.tar.xz $url]} {
            exec tar -xJf $file -C $dir
        } else {
            exec tar -xzf $file -C $dir
        }
        file delete $file
    }
    set ch [open [file join $dir .done] w]
    puts $ch $version
    close $ch
    puts $dir
}
