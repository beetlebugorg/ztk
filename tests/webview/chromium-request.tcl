# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# `-request` with the Chromium engine (ztk#1898): the script answers each
# request of the page. A server of this script on the loopback address
# gives the page and the files; the script serves a script from Tcl,
# blocks an image, moves a style sheet to another URL, and adds a header.
# Run it with the Chromium package:
#   ztk --headless --clock real --allow chromium,socket,event tests/webview/chromium-request.tcl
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

# The server. Chromium opens spare connections with no request, so each
# connection reads its lines when they come.
set served {}
proc serve {ch addr port} {
    fconfigure $ch -blocking 0 -translation crlf -buffering full
    fileevent $ch readable [list readLine $ch]
}
proc readLine {ch} {
    global head
    if {[gets $ch l] < 0} {
        if {[eof $ch]} {close $ch}
        return
    }
    if {$l ne ""} {lappend head($ch) $l; return}
    set lines $head($ch)
    unset head($ch)
    set path [lindex [lindex $lines 0] 1]
    lappend ::served $path
    set extra ""
    foreach h [lrange $lines 1 end] {
        if {[string match -nocase x-ztk:* $h]} {set extra [string trim [string range $h 6 end]]}
    }
    switch -- $path {
        / {set type text/html; set body {<link rel=stylesheet href=/old.css><script src=/tcl.js></script><img src=/no.png><p id=p>request</p>}}
        /new.css {set type text/css; set body {p {color: rgb(255, 0, 0)}}}
        /echo {set type text/plain; set body "header $extra"}
        default {set type text/plain; set body missing}
    }
    fconfigure $ch -translation {crlf binary}
    puts $ch "HTTP/1.1 200 OK\nContent-Type: $type\nContent-Length: [string length $body]\nAccess-Control-Allow-Origin: *\nConnection: close\n"
    puts -nonewline $ch $body
    close $ch
}
set srv [socket -server serve -myaddr 127.0.0.1 0]
set port [lindex [fconfigure $srv -sockname] 2]
set base http://127.0.0.1:$port

set asked {}
proc answer {r} {
    lappend ::asked [dict get $r url]
    switch -glob -- [dict get $r url] {
        */old.css {return [list url $::base/new.css]}
        */tcl.js {return {status 200 mime text/javascript body {window.fromTcl = 7;}}}
        */no.png {return {block 1}}
        */echo {return {headers {X-Ztk from-tcl}}}
    }
    return {}
}

ztk::webview .w -engine chromium -width 300 -height 200 -request answer
pack .w
.w traffic on
set reqs {}
bind .w <<WebviewRequest>> {lappend ::reqs %d}
bind .w <<WebviewLoaded>> {set ::loaded 1}
.w load $base/
wait ::loaded 15000
after 500 {set ::t 1}; vwait ::t

check "the script got the page: $asked" {"$base/" in $asked}
check "the script got each file: $asked" {"$base/old.css" in $asked && "$base/tcl.js" in $asked && "$base/no.png" in $asked}
check "the server gave the page" {"/" in $served}
check "the server got no request of the script of Tcl: $served" {"/tcl.js" ni $served}
check "the server got no request of the blocked image: $served" {"/no.png" ni $served}
check "the server got the new URL of the style sheet: $served" {"/new.css" in $served && "/old.css" ni $served}
check "the script of Tcl ran" {[.w eval {String(window.fromTcl)}] eq "7"}
check "the style sheet of the new URL applies" {[.w eval {getComputedStyle(document.getElementById('p')).color}] eq "rgb(255, 0, 0)"}
foreach r $reqs {dict set by [lindex [split [dict get $r url] /] end] $r}
check "the blocked image has an error" {[dict exists $by no.png] && [dict get $by no.png error] ne ""}
check "the script of Tcl has its status and type" {[dict exists $by tcl.js] && [dict get $by tcl.js status] == 200 && [dict get $by tcl.js mime] eq "text/javascript"}

.w eval -command {set ::echo} {fetch('/echo').then(r => r.text())}
wait ::echo 10000
check "the header of the script reached the server: $::echo" {$::echo eq "header from-tcl"}

# A bad answer lets the request go on as it is.
set errors {}
proc bgerror {m} {lappend ::errors $m}
.w configure -request {apply {{r} {return {nope 1}}}}
.w eval -command {set ::plain} {fetch('/echo').then(r => r.text())}
wait ::plain 10000
check "a bad answer lets the request go on: $::plain" {$::plain eq "header "}
check "a bad answer is a background error: $errors" {[string match {*bad key "nope"*} [lindex $errors 0]]}

.w configure -request {}
set asked {}
.w reload
unset ::loaded
wait ::loaded 15000
check "no script after -request {}: $asked" {[llength $asked] == 0}

destroy .w
close $srv
puts "engine: chromium"
puts "webview request: $pass pass, $fail fail"
exit
