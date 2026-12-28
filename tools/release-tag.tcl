# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Tags a release. The files of the bindings that api-gen writes are not
# in git on main (ztk#2327). `go get` and a Cargo dependency on git read
# the tree of the tag, so the tag points to a commit with these files.
# The commit is not on main.
#
#   tclsh tools/release-tag.tcl VERSION
#
# The tool runs in a clean checkout of main at origin/main:
#
# 1. `zig build bindings` writes the files.
# 2. A commit on top of main, with no branch, adds each file of bindings/
#    that git ignores and that api-gen wrote: a file with the marker of
#    api-gen on its first line, and bindings/langs.json.
# 3. The tags vVERSION and bindings/go/vVERSION name that commit, and the
#    push sends only the tags. .github/workflows/release.yml runs.
# 4. The checkout goes back to main.

proc run {args} {
    puts "\$ [join $args]"
    exec {*}$args >@ stdout 2>@ stderr
}

proc out {args} { string trim [exec {*}$args] }

if {[llength $argv] != 1} {
    puts stderr "usage: tclsh tools/release-tag.tcl VERSION"
    exit 2
}
set version [string trimleft [lindex $argv 0] v]
set tags [list v$version bindings/go/v$version]
cd [file dirname [file dirname [file normalize [info script]]]]

# A tag cannot be taken back, so a slip of a key must not make one.
set f [open build.zig.zon]
regexp -line {^ *\.version = "([^"]+)"} [read $f] -> code
close $f
if {$version ne $code} {
    puts stderr "release-tag: build.zig.zon has the version $code, and not $version"
    exit 1
}

if {[out git status --porcelain --untracked-files=no] ne ""} {
    puts stderr "release-tag: the tree has changes: commit or stash them first"
    exit 1
}
if {[out git rev-parse --abbrev-ref HEAD] ne "main"} {
    puts stderr "release-tag: the checkout is not on main"
    exit 1
}
run git fetch -q origin main
if {[out git rev-parse HEAD] ne [out git rev-parse origin/main]} {
    puts stderr "release-tag: main is not at origin/main"
    exit 1
}
foreach t $tags {
    if {![catch {exec git rev-parse -q --verify refs/tags/$t}]} {
        puts stderr "release-tag: the tag $t exists"
        exit 1
    }
}

run zig build bindings
source tools/release-bindings.tcl
set files [releaseBindings]
if {![llength $files]} {
    puts stderr "release-tag: api-gen wrote no file"
    exit 1
}
run git checkout -q --detach
try {
    run git add -f {*}$files
    run git commit -q -m "ztk $version: the generated bindings" -m "The files of the bindings that api-gen writes, which are not on main (ztk#2327)."
    foreach t $tags { run git tag $t }
    run git push origin {*}[lmap t $tags {string cat refs/tags/ $t}]
} finally {
    run git checkout -q main
}
puts "release-tag: pushed [join $tags {, }]"
