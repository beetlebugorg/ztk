# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# `.w traffic on` and <<WebviewRequest>> with the Chromium engine
# (ztk#1898). A server of this script on the loopback address gives a
# page, a style sheet, and a 404 for a script. Each request gives one
# event with a dict, and `traffic off` stops the events.
# Run it with the Chromium package:
#   ztk --headless --clock real --allow chromium,socket,event tests/webview/chromium-traffic.tcl
set pass 0
set fail 0
proc check {what ok} {
    if {[uplevel 1 [list expr $ok]]} {incr ::pass} else {incr ::fail; puts "FAIL: $what"}
}

# Chromium opens spare connections with no request, so each connection
# reads its lines when they come.
proc serve {ch addr port} {
    fconfigure $ch -blocking 0 -translation crlf -buffering full
    fileevent $ch readable [list readLine $ch]
}
proc readLine {ch} {
    global line
    if {[gets $ch l] < 0} {
        if {[eof $ch]} {close $ch}
        return
    }
    if {![info exists line($ch)]} {set line($ch) $l; return}
    if {$l ne ""} return
    set path [lindex $line($ch) 1]
    unset line($ch)
    switch -- $path {
        / {set code 200; set type text/html; set body {<link rel=stylesheet href=/a.css><script src=/gone.js></script><p>traffic</p>}}
        /a.css {set code 200; set type text/css; set body {p {color: red}}}
        default {set code 404; set type text/plain; set body missing}
    }
    fconfigure $ch -translation {crlf binary}
    puts $ch "HTTP/1.1 $code X\nContent-Type: $type\nContent-Length: [string length $body]\nConnection: close\n"
    puts -nonewline $ch $body
    close $ch
}
set srv [socket -server serve -myaddr 127.0.0.1 0]
set port [lindex [fconfigure $srv -sockname] 2]
set base http://127.0.0.1:$port

ztk::webview .w -engine chromium -width 300 -height 200
pack .w
check "traffic is off at the start" {[.w traffic] eq 0}
.w traffic on
check "traffic on" {[.w traffic] eq 1}
set reqs {}
bind .w <<WebviewRequest>> {lappend ::reqs %d}
bind .w <<WebviewLoaded>> {set ::loaded 1}
.w load $base/
after 15000 {set ::loaded 0}
vwait ::loaded
# The events of the sub-resources may come after the load.
after 500 {set ::t 1}; vwait ::t

set by {}
foreach r $reqs {
    dict set by [lindex [split [dict get $r url] /] end] $r
}
check "a request of the page, the style sheet, and the script: [dict keys $by]" {[dict size $by] >= 3}
set keys {id method url type status mime bytes start response end error}
foreach {name type code mime} {{} mainframe 200 text/html a.css stylesheet 200 text/css gone.js script 404 text/plain} {
    if {![dict exists $by $name]} {check "no request of /$name" 0; continue}
    set r [dict get $by $name]
    check "the keys of /$name: [dict keys $r]" {[dict keys $r] eq $keys}
    check "the method of /$name" {[dict get $r method] eq "GET"}
    check "the type of /$name: [dict get $r type]" {[dict get $r type] eq $type}
    check "the status of /$name: [dict get $r status]" {[dict get $r status] == $code}
    check "the MIME type of /$name: [dict get $r mime]" {[dict get $r mime] eq $mime}
    check "the times of /$name: [dict get $r start] [dict get $r response] [dict get $r end]" {
        [dict get $r start] <= [dict get $r response] && [dict get $r response] <= [dict get $r end]
    }
}
if {[dict exists $by a.css]} {
    check "the bytes of /a.css" {[dict get $by a.css bytes] == 14}
    check "no error for /a.css" {[dict get $by a.css error] eq ""}
}

.w traffic off
set reqs {}
.w reload
after 15000 {set ::loaded 0}
vwait ::loaded
after 500 {set ::t 1}; vwait ::t
check "no event after traffic off: [llength $reqs]" {[llength $reqs] == 0}

check "a bad value" {[catch {.w traffic maybe}]}
# The engine of the system has no traffic.
ztk::webview .s -engine system -width 50 -height 50
pack .s
check "the error of the engine of the system" {[catch {.s traffic on} msg opts] && [dict get $opts -errorcode] eq {ZTK WEBVIEW UNSUPPORTED}}
check "traffic stays off: [.s traffic]" {[.s traffic] eq 0}
destroy .s
destroy .w
close $srv
puts "engine: chromium"
puts "webview traffic: $pass pass, $fail fail"
exit
