# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Signs and publishes a release. It runs on the machine of the owner, with
# tclsh, zig, and gh. The release workflow makes a draft release and holds
# no key; the Ed25519 signature of the owner is what lets the release out.
#
#   tclsh tools/release-sign.tcl VERSION ?--key-cmd CMD? ?--dry? ?--repo OWNER/NAME?
#
# 1. It downloads each file of the draft release vVERSION into a temp
#    folder. It shows the commit of the tag and stops when the commit is
#    not on main, or when a file has no build attestation of GitHub from
#    release.yml at that commit (gh attestation verify). It checks each
#    file against SHA256SUMS (tools/release-verify.zig).
# 2. It reads the secret key (64 hex digits) from the output of CMD, for
#    example a command of a password manager, or else asks for it on the
#    terminal with the echo off. The key stays in memory: it goes to
#    tools/runtime-sign.zig on its standard input, and is never written to
#    a file, put in a command line, or printed.
# 3. It signs SHA256SUMS and the manifest of the runtimes, and checks
#    SHA256SUMS.sig against the public key of src/bundle/runtime-key.txt,
#    so a wrong key stops here.
# 4. It uploads SHA256SUMS.sig and ztk-runtimes-VERSION.json.sig, then
#    publishes the draft as the latest release.
#
# --dry does everything but the upload and the publish.
# Exit status: 0 on success, 1 on a failed check, 2 on a wrong call.

set root [file dirname [file dirname [file normalize [info script]]]]
cd $root

proc die {msg} {
    puts stderr "release-sign.tcl: $msg"
    cleanup
    exit 1
}

set work ""
proc cleanup {} {
    global work
    if {$work ne ""} { catch {file delete -force $work} }
}

proc run {args} {
    puts "\$ [join $args]"
    if {[catch {exec {*}$args >@ stdout 2>@ stderr} err]} { die "failed: [lindex $args 0] [lindex $args 1]" }
}

# The secret key from the terminal, with the echo off.
proc ask {} {
    puts -nonewline stderr "Secret key (64 hex digits, not shown): "
    flush stderr
    exec stty -echo <@ stdin
    set rc [catch {gets stdin line} err]
    catch {exec stty echo <@ stdin}
    puts stderr ""
    if {$rc} { die "cannot read the key: $err" }
    return $line
}

set version ""
set keycmd ""
set dry 0
set repo beetlebugorg/ztk
set args $argv
while {[llength $args]} {
    set args [lassign $args a]
    switch -- $a {
        --dry { set dry 1 }
        --key-cmd { if {![llength $args]} { set version "" ; break } ; set args [lassign $args keycmd] }
        --repo { if {![llength $args]} { set version "" ; break } ; set args [lassign $args repo] }
        default {
            if {$version ne "" || [string match -* $a]} { set version ""; break }
            set version $a
        }
    }
}
if {![regexp {^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$} $version]} {
    puts stderr "usage: tclsh tools/release-sign.tcl VERSION ?--key-cmd CMD? ?--dry? ?--repo OWNER/NAME?"
    puts stderr "VERSION is the tag with no v, for example 1.0.0-beta.26."
    exit 2
}
set tag v$version

set work [string trim [exec mktemp -d [expr {[info exists ::env(TMPDIR)] ? [string trimright $::env(TMPDIR) /] : "/tmp"}]/ztk-sign.XXXXXX]]
set dl $work/dl
set bin $work/bin
file mkdir $dl $bin

# The release must be a draft.
if {[catch {exec gh release view $tag -R $repo --json isDraft -q .isDraft} draft]} { die "no release $tag in $repo: $draft" }
if {[string trim $draft] ne "true"} { die "the release $tag is not a draft" }

run gh release download $tag -R $repo -D $dl --clobber
# An earlier signature of the draft is not trusted: the run makes new ones.
foreach f [glob -nocomplain -directory $dl *.sig] { file delete $f }
set manifest ztk-runtimes-$version.json
if {![file isfile $dl/SHA256SUMS]} { die "the draft has no SHA256SUMS" }
if {![file isfile $dl/$manifest]} { die "the draft has no $manifest" }

# Where each file comes from. SHA256SUMS and the files are both from the
# draft, so a token that can write to the draft can change a file and
# SHA256SUMS together, and the check of SHA256SUMS still passes. Each file
# must have a build attestation of GitHub: made by release.yml of this
# repository, for the tag, at the commit of the tag, on a runner of
# GitHub. The commit must be on main. A file with no such proof stops the
# run before the key is read.
if {[catch {exec gh api repos/$repo/commits/$tag --jq .sha} commit] || ![regexp {^[0-9a-f]{40}$} [set commit [string trim $commit]]]} {
    die "cannot read the commit of $tag: $commit"
}
puts "the tag $tag is the commit $commit"
proc gh {args} {
    if {[catch {exec gh {*}$args} out]} { die "gh [lrange $args 0 1] failed: $out" }
    return [string trim $out]
}
proc onMain {repo c} { expr {[gh api repos/$repo/compare/$c...main --jq .status] in {identical ahead}} }
# The entries {MODE SHA PATH} of a tree, recursive with -r.
proc treeLines {repo tree {recursive 0}} {
    set q [expr {$recursive ? "?recursive=1" : ""}]
    set out {}
    foreach l [split [gh api repos/$repo/git/trees/$tree$q --jq {.tree[] | "\(.mode) \(.sha) \(.path)"}] \n] {
        if {[regexp {^(\S+) (\S+) (.+)$} $l -> mode sha path]} { lappend out [list $mode $sha $path] }
    }
    return $out
}
# tools/release-tag.tcl tags a commit on top of main that adds the
# generated files of bindings/ (ztk#2327). Such a commit has one parent on
# main, the same tree outside bindings/, and each file of bindings/ of the
# parent with no change.
if {![onMain $repo $commit]} {
    lassign [gh api repos/$repo/git/commits/$commit --jq {"\(.tree.sha) \(.parents | map(.sha) | join(" "))"}] tree parent extra
    if {$parent eq "" || $extra ne ""} { die "the commit $commit of $tag is not on main and has no single parent" }
    if {![onMain $repo $parent]} { die "the commit $commit of $tag is not on main, and its parent $parent is not on main" }
    set ptree [lindex [gh api repos/$repo/git/commits/$parent --jq .tree.sha] 0]
    set top {}; foreach l [treeLines $repo $tree] { dict set top [lindex $l 2] $l }
    set ptop {}; foreach l [treeLines $repo $ptree] { dict set ptop [lindex $l 2] $l }
    dict for {name l} $ptop {
        if {$name eq "bindings"} continue
        if {![dict exists $top $name] || [dict get $top $name] ne $l} { die "the commit $commit of $tag changes $name: only bindings/ may change" }
    }
    dict for {name l} $top {
        if {![dict exists $ptop $name]} { die "the commit $commit of $tag adds $name: only bindings/ may change" }
    }
    if {[dict exists $ptop bindings]} {
        set new {}; foreach l [treeLines $repo [lindex [dict get $top bindings] 1] 1] { dict set new [lindex $l 2] $l }
        foreach l [treeLines $repo [lindex [dict get $ptop bindings] 1] 1] {
            set f [lindex $l 2]
            if {[lindex $l 0] eq "040000"} continue
            if {![dict exists $new $f] || [dict get $new $f] ne $l} { die "the commit $commit of $tag changes bindings/$f: it may only add files" }
        }
    }
    puts "the commit $commit is the parent $parent on main with files added under bindings/ only"
}
foreach f [lsort [glob -directory $dl -tails *]] {
    if {[catch {exec gh attestation verify $dl/$f -R $repo \
            --signer-workflow $repo/.github/workflows/release.yml \
            --source-ref refs/tags/$tag --source-digest $commit \
            --deny-self-hosted-runners 2>@1} out]} {
        die "$f has no build attestation of release.yml at $commit: [string trim $out]"
    }
}
puts "each file of $tag was built by release.yml at $commit"

run zig build-exe tools/runtime-sign.zig -femit-bin=$bin/runtime-sign
run zig build-exe tools/release-verify.zig -femit-bin=$bin/release-verify
run $bin/release-verify $dl --unsigned

if {$keycmd ne ""} {
    if {[catch {exec sh -c $keycmd 2>@ stderr} key]} { die "the key command failed" }
} else {
    set key [ask]
}
set key [string trim $key]
if {![regexp {^[0-9a-fA-F]{64}$} $key]} { die "the key is not 64 hex digits" }

# The key goes to the signer on its standard input.
proc sign {bin file key} {
    set ch [open [list |$bin/runtime-sign sign-file $file 2>@1] r+]
    puts $ch $key
    close $ch write
    set out [read $ch]
    if {[catch {close $ch} err]} { die "the signer failed: $out" }
    puts [string trim $out]
}
sign $bin $dl/SHA256SUMS $key
sign $bin $dl/$manifest $key
set key ""

# A key that is not the key of the release stops here.
run $bin/release-verify $dl

if {$dry} {
    puts "dry run: not uploaded, not published: SHA256SUMS.sig $manifest.sig of $tag in $repo"
    cleanup
    exit 0
}
run gh release upload $tag $dl/SHA256SUMS.sig $dl/$manifest.sig -R $repo --clobber
run gh release edit $tag -R $repo --draft=false --latest
puts "published $tag"
cleanup
