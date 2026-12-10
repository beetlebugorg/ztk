# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks that `go get github.com/beetlebugorg/ztk/bindings/go@VERSION`
# downloads only the Go module of the binding, and not the whole
# repository as the module github.com/beetlebugorg/ztk (the go.mod in the
# root of the repository has the reason).
#
#   tclsh tests/go-get-check.tcl
#
# It clones the commit HEAD of this repository into a new folder, tags it
# v1.0.0-check.1 and bindings/go/v1.0.0-check.1, and runs go get with
# GOPROXY=direct: a setting of git sends the URL of GitHub to the clone,
# so the go command reads the tags and the files as from GitHub, with no
# network. It prints the time and the size of each module zip.
# Exit status: 0 when go get downloads only the module of the binding.

set root [file dirname [file dirname [file normalize [info script]]]]
set base [expr {[info exists env(TMPDIR)] ? $env(TMPDIR) : "/tmp"}]
set tmp [file join $base ztk-go-get.[pid]]
file delete -force $tmp
file mkdir $tmp
set version v1.0.0-check.1

proc run {dir args} {
    set old [pwd]
    cd $dir
    set rc [catch {exec {*}$args 2>@1} out]
    cd $old
    if {$rc} { error "[join $args]: $out" }
    return $out
}

set fail 0
if {[catch {
    run $tmp git clone -q --no-tags $root repo
    run $tmp/repo git tag $version
    run $tmp/repo git tag bindings/go/$version
    set f [open $tmp/gitconfig w]
    puts $f "\[url \"$tmp/repo\"\]\n\tinsteadOf = https://github.com/beetlebugorg/ztk\n\[protocol \"file\"\]\n\tallow = always"
    close $f
    set env(GIT_CONFIG_GLOBAL) $tmp/gitconfig
    set env(GOPROXY) direct
    set env(GOSUMDB) off
    set env(GOFLAGS) -modcacherw
    set env(GOMODCACHE) $tmp/mod
    set env(GOCACHE) $tmp/cache
    file mkdir $tmp/app
    run $tmp/app go mod init example.com/app
    set t0 [clock milliseconds]
    run $tmp/app go get github.com/beetlebugorg/ztk/bindings/go@$version
    puts "go get: [format %.1f [expr {([clock milliseconds] - $t0) / 1000.0}]] s"
    set dl $tmp/mod/cache/download/github.com/beetlebugorg/ztk
    set binding [glob -nocomplain $dl/bindings/go/@v/*.zip]
    set whole [glob -nocomplain $dl/@v/*.zip]
    foreach z [concat $binding $whole] {
        puts "  [string range $z [string length $dl/] end]: [file size $z] bytes"
    }
    if {![llength $binding]} { puts "FAIL: no zip of the module of the binding"; set fail 1 }
    if {[llength $whole]} { puts "FAIL: go get downloaded the whole repository"; set fail 1 }
} msg]} {
    puts "FAIL: $msg"
    set fail 1
}
file delete -force $tmp
if {!$fail} { puts "ok go get" }
exit $fail
