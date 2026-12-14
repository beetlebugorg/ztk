# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# `.w cookies get|set|delete` with the Chromium engine (ztk#1898). A
# server of this script on the loopback address sets a cookie with its
# page; Tcl reads it, sets a cookie that the page sees, and deletes it.
# Run it with the Chromium package:
#   ztk --headless --clock real --allow chromium,socket,event tests/webview/chromium-cookies.tcl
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
    set body {<p>cookies</p>}
    fconfigure $ch -translation {crlf binary}
    puts $ch "HTTP/1.1 200 OK\nContent-Type: text/html\nSet-Cookie: server=one; Path=/\nContent-Length: [string length $body]\nConnection: close\n"
    puts -nonewline $ch $body
    close $ch
}
set srv [socket -server serve -myaddr 127.0.0.1 0]
set port [lindex [fconfigure $srv -sockname] 2]
set base http://127.0.0.1:$port

ztk::webview .w -engine chromium -width 300 -height 200
pack .w
bind .w <<WebviewLoaded>> {set ::loaded 1}
.w load $base/
wait ::loaded 15000

proc byName {list} {
    set out {}
    foreach c $list {dict set out [dict get $c name] $c}
    return $out
}
set got [byName [.w cookies get $base/]]
check "the cookie of the server: [dict keys $got]" {[dict exists $got server] && [dict get $got server value] eq "one"}
check "the domain of the cookie" {[dict get $got server domain] eq "127.0.0.1"}

.w cookies set tcl two -url $base/ -path /
check "the page sees the cookie of Tcl: [.w eval document.cookie]" {[string match *tcl=two* [.w eval document.cookie]]}
set got [byName [.w cookies get $base/]]
check "cookies get has the cookie of Tcl" {[dict exists $got tcl] && [dict get $got tcl value] eq "two"}

.w cookies set secret three -url $base/ -httponly 1
check "the page does not see an HttpOnly cookie" {![string match *secret* [.w eval document.cookie]]}
set got [byName [.w cookies get $base/]]
check "the HttpOnly cookie" {[dict exists $got secret] && [dict get $got secret httpOnly] eq "true"}

.w cookies delete tcl -url $base/
set got [byName [.w cookies get $base/]]
check "the cookie of Tcl is gone: [dict keys $got]" {![dict exists $got tcl] && [dict exists $got server]}

check "a bad option" {[catch {.w cookies set a b -nope 1}]}
check "a bad word" {[catch {.w cookies eat}]}
ztk::webview .s -engine system -width 50 -height 50
pack .s
check "the engine of the system has no cookies" {[catch {.s cookies get} m o] && [dict get $o -errorcode] eq {ZTK WEBVIEW UNSUPPORTED}}
destroy .s .w
close $srv
puts "engine: chromium"
puts "webview cookies: $pass pass, $fail fail"
exit
