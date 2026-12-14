# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# `-downloads` and <<WebviewDownload>> with the Chromium engine
# (ztk#1898). A server of this script on the loopback address gives a
# file as an attachment. With no -downloads the download stops; with a
# folder the file goes there, and the events give its progress.
# Run it with the Chromium package:
#   ztk --headless --clock real --allow chromium,socket,event,file tests/webview/chromium-download.tcl
set pass 0
set fail 0
proc check {what ok} {
    if {[uplevel 1 [list expr $ok]]} {incr ::pass} else {incr ::fail; puts "FAIL: $what"}
}
proc wait {var ms} {
    if {[info exists $var]} return
    set id [after $ms [list set $var timeout]]
    vwait $var
    after cancel $id
}
set content [string repeat "ztk download\n" 1000]
proc serve {ch addr port} {
    fconfigure $ch -blocking 0 -translation crlf -buffering full
    fileevent $ch readable [list readLine $ch]
}
proc readLine {ch} {
    if {[gets $ch l] < 0} {
        if {[eof $ch]} {close $ch}
        return
    }
    if {$l ne ""} return
    fconfigure $ch -translation {crlf binary}
    puts $ch "HTTP/1.1 200 OK\nContent-Type: application/octet-stream\nContent-Disposition: attachment; filename=\"../notes.txt\"\nContent-Length: [string length $::content]\nConnection: close\n"
    puts -nonewline $ch $::content
    close $ch
}
set srv [socket -server serve -myaddr 127.0.0.1 0]
set port [lindex [fconfigure $srv -sockname] 2]
set base http://127.0.0.1:$port

set dir [file normalize [file join [pwd] .ztk-download-test]]
file delete -force $dir
file mkdir $dir

ztk::webview .w -engine chromium -width 300 -height 200
pack .w
set events {}
bind .w <<WebviewDownload>> {
    lappend ::events %d
    if {[dict get %d state] ne "progress"} {set ::done %d}
}
check "-downloads is empty at the start" {[.w cget -downloads] eq ""}
.w load $base/blocked.txt
after 3000 {set ::t 1}; vwait ::t
check "no download with no -downloads: $events" {[llength $events] == 0}
check "no file with no -downloads" {[llength [glob -nocomplain -directory $dir *]] == 0}

.w configure -downloads $dir
check "cget -downloads" {[.w cget -downloads] eq $dir}
.w load $base/file.txt
wait ::done 15000
check "the download ends: $::done" {$::done ne "timeout" && [dict get $::done state] eq "complete"}
if {$::done ne "timeout"} {
    # Chromium gives "../notes.txt" as "_notes.txt".
    check "the file is in the folder: [dict get $::done file]" {[file dirname [dict get $::done file]] eq $dir && [string match *notes.txt [dict get $::done file]]}
    check "the bytes of the download" {[dict get $::done received] == [string length $content]}
    check "the URL of the download" {[dict get $::done url] eq "$base/file.txt"}
    check "the percent" {[dict get $::done percent] == 100}
}
set f [expr {$::done eq "timeout" ? "" : [dict get $::done file]}]
check "the file has the content" {[file exists $f] && [file size $f] == [string length $content]}
check "no file outside the folder" {![file exists [file join [file dirname $dir] notes.txt]]}

destroy .w
close $srv
file delete -force $dir
puts "engine: chromium"
puts "webview download: $pass pass, $fail fail"
exit
