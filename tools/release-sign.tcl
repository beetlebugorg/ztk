# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Signs and publishes a release. It runs on the machine of the owner, with
# tclsh, zig, and gh. The release workflow makes a draft release and holds
# no key; the Ed25519 signature of the owner is what lets the release out.
#
#   tclsh tools/release-sign.tcl VERSION ?--key-cmd CMD? ?--dry? ?--repo OWNER/NAME?
#
# 1. It downloads each file of the draft release vVERSION into a temp
#    folder. It shows the commit of the tag. A commit off main must be
#    the commit of tools/release-tag.tcl: its one parent on main plus the
#    bindings that `zig build bindings` makes again here from the parent,
#    byte for byte. It stops when a file has no build attestation of
#    GitHub from release.yml at that commit (gh attestation verify). It
#    checks each file against SHA256SUMS (tools/release-verify.zig).
#    It runs in a git checkout of the repository with zig, for the
#    bindings.
# 2. It reads the secret key (64 hex digits) from the output of CMD, for
#    example a command of a password manager, or else asks for it on the
#    terminal with the echo off. The key stays in memory: it goes to
#    tools/runtime-sign.zig on its standard input, and is never written to
#    a file, put in a command line, or printed.
# 3. It signs SHA256SUMS and the manifest of the runtimes, and checks
#    SHA256SUMS.sig against the public key of src/bundle/runtime-key.txt,
#    so a wrong key stops here.
# 4. It uploads SHA256SUMS.sig and ztk-runtimes-VERSION.json.sig, checks
#    that the names and the sha256 of the files of the draft are those
#    that it checked and signed and that the tag is still at the same
#    commit, publishes the draft as the latest release, and checks both
#    again. After a failed check of the published release, or when GitHub
#    does not answer, the release goes back to a draft.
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
    if {$work ne ""} { catch {file delete -force $work}; catch {exec git worktree prune} }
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
# With tags/ before the name, a branch of the same name does not count.
proc tagCommit {repo tag} {
    set c [string trim [exec gh api repos/$repo/commits/tags/$tag --jq .sha]]
    if {![regexp {^[0-9a-f]{40}$} $c]} { error "no commit: $c" }
    return $c
}
if {[catch {tagCommit $repo $tag} commit]} { die "cannot read the commit of $tag: $commit" }
puts "the tag $tag is the commit $commit"
proc gh {args} {
    if {[catch {exec gh {*}$args} out]} { die "gh [lrange $args 0 1] failed: $out" }
    return [string trim $out]
}
proc onMain {repo c} { expr {[gh api repos/$repo/compare/$c...main --jq .status] in {identical ahead}} }
# tools/release-tag.tcl tags a commit on top of main that adds the
# generated files of bindings/ (ztk#2327). Such a commit must have one
# parent on main and be that parent plus the files that `zig build
# bindings` makes from it. The tool makes them again in a worktree of the
# parent, stages them as release-tag.tcl does, and compares the trees:
# the same tree is the same bytes in each file. A fix release made off
# main goes to main first, and this check refuses it until then.
if {![onMain $repo $commit]} {
    lassign [gh api repos/$repo/git/commits/$commit --jq {.parents | map(.sha) | join(" ")}] parent extra
    if {$parent eq "" || $extra ne ""} { die "the commit $commit of $tag is not on main and has no single parent" }
    if {![onMain $repo $parent]} { die "the commit $commit of $tag is not on main, and its parent $parent is not on main" }
    puts "the commit $commit of $tag is off main; its parent $parent is on main"
    foreach c [list $parent $commit] {
        if {[catch {exec git cat-file -e $c^{commit}}]} { run git fetch -q origin $c }
    }
    set rebuild $work/rebuild
    run git worktree add -q --detach $rebuild $parent
    set here [pwd]
    try {
        cd $rebuild
        run zig build bindings
        source $root/tools/release-bindings.tcl
        set files [releaseBindings]
        if {![llength $files]} { die "zig build bindings at $parent wrote no file" }
        exec -ignorestderr git -c core.autocrlf=false -c core.safecrlf=false add -f {*}$files
        set made [string trim [exec git write-tree]]
    } finally {
        cd $here
        catch {exec git worktree remove --force $rebuild}
    }
    set want [string trim [exec git rev-parse $commit^{tree}]]
    if {$made ne $want} {
        die "the commit $commit of $tag is not its parent $parent plus the bindings that zig build bindings makes from it (tree $want, made $made)"
    }
    puts "the commit $commit is its parent $parent plus [llength $files] generated files of bindings/, byte for byte"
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
    set ch [open "|[list $bin/runtime-sign sign-file $file] 2>@1" r+]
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

# The draft can change between the download and the publish. GitHub gives
# the sha256 of each file of a release, so the tool compares the names and
# the digests of the draft with the files that it checked and signed:
# before the publish, and again after it. The tag can move too, and then
# the source archives of the release and `go get` take another commit
# while each file stays the same, so the tool reads the tag again each
# time. After a failed check of the published release, the release goes
# back to a draft.
proc sha256 {f} {
    foreach cmd {{sha256sum} {shasum -a 256}} {
        if {![catch {exec {*}$cmd < $f} out]} { return [lindex $out 0] }
    }
    die "no sha256sum or shasum for $f"
}
proc filesOf {dir {pattern *}} {
    lsort [lmap f [glob -nocomplain -directory $dir -tails $pattern] {string cat $f " sha256:" [sha256 $dir/$f]}]
}
# An error goes to the caller, which may have to make a draft again: no `gh`
# of this file here, as it ends the tool.
proc assetsOf {repo tag} {
    lsort [split [exec gh release view $tag -R $repo --json assets --jq {.assets[] | "\(.name) \(.digest)"}] \n]
}
# 1 when the release has the files WANT, and no others but those with a
# name in IGNORE, and the tag is at COMMIT. No answer of GitHub gives 0.
proc sameDraft {repo tag commit want when {ignore {}}} {
    if {[catch {
        set have [lmap l [assetsOf $repo $tag] {if {[lindex $l 0] in $ignore} continue; set l}]
        set now [tagCommit $repo $tag]
    } err]} {
        puts stderr "release-sign.tcl: $when, GitHub did not say what is in the release: $err"
        return 0
    }
    if {$now ne $commit} {
        puts stderr "release-sign.tcl: $when, the tag $tag is at $now, and the files are from $commit"
        return 0
    }
    if {$have eq $want} { return 1 }
    foreach l $have { if {$l ni $want} { puts stderr "release-sign.tcl: $when, the release has $l" } }
    foreach l $want { if {$l ni $have} { puts stderr "release-sign.tcl: $when, the release lacks $l" } }
    return 0
}
set checked [filesOf $dl]

if {$dry} {
    # The draft has no signature yet, or those of a run that stopped after
    # its upload. The next run replaces them, so they do not count here.
    set sigs [list SHA256SUMS.sig $manifest.sig]
    set unsigned [lmap l $checked {if {[lindex $l 0] in $sigs} continue; set l}]
    if {![sameDraft $repo $tag $commit $unsigned "at the end of the dry run" $sigs]} { die "the draft $tag or its tag changed during the run" }
    puts "dry run: not uploaded, not published: SHA256SUMS.sig $manifest.sig of $tag in $repo"
    cleanup
    exit 0
}
run gh release upload $tag $dl/SHA256SUMS.sig $dl/$manifest.sig -R $repo --clobber
if {![sameDraft $repo $tag $commit $checked "before the publish"]} { die "the draft $tag is not what was checked and signed: it stays a draft" }
run gh release edit $tag -R $repo --draft=false --latest
if {![sameDraft $repo $tag $commit $checked "after the publish"]} {
    if {[catch {exec gh release edit $tag -R $repo --draft=true} err]} {
        die "the release $tag is PUBLISHED and is not what was checked and signed, and it did not go back to a draft: make it a draft by hand now ($err)"
    }
    die "the published release $tag is not what was checked and signed: it is a draft again"
}
puts "published $tag"
cleanup
