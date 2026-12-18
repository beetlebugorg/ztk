# Tests of the pairing page of Workshop (examples/workshop/lib/pair.tcl)
# over loopback: the secrets, a request with no code or a wrong code, the
# page, and a form that reaches the callback.
#
# Run: ztk --headless --allow socket,random,event,file,channels tests/workshop-pair.tcl
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

source [file join [file dirname [info script]] .. examples workshop lib pair.tcl]
set fails 0
proc check {name got want} {
    if {[string match $want $got]} { puts "ok   $name" } else { puts "FAIL $name: got [string range $got 0 200], want $want"; incr ::fails }
}

# A request from a client socket, read with the event loop, as the
# server is in this interpreter.
proc fetch {port text {from ""}} {
    set s [expr {$from eq "" ? [socket 127.0.0.1 $port] : [socket -myaddr $from 127.0.0.1 $port]}]
    fconfigure $s -translation binary -blocking 0
    puts -nonewline $s $text
    flush $s
    set ::got ""
    fileevent $s readable [list apply {{s} {
        append ::got [read $s]
        if {[eof $s]} { close $s; set ::done 1 }
    }} $s]
    after 5000 {set ::done 1}
    vwait ::done
    return $::got
}

set sec [::workshop::pair::secrets]
check ssid [dict get $sec ssid] {setup-[A-Z2-9][A-Z2-9][A-Z2-9][A-Z2-9]-[A-Z2-9][A-Z2-9][A-Z2-9][A-Z2-9]}
check password-length [string length [dict get $sec password]] 20
check no-ambiguous [regexp {[01OIL]} [dict get $sec password][dict get $sec code]] 0
check new-each-time [expr {[dict get [::workshop::pair::secrets] password] ne [dict get $sec password]}] 1

set code [dict get $sec code]
set ::seen {}
proc took {args} { lappend ::seen $args }
set port [::workshop::pair::start 0 $code {{wifi {Wi-Fi password} secret} {key {Key} secret} {name {Name} text}} took]
check no-code [fetch $port "GET / HTTP/1.1\r\nHost: x\r\n\r\n"] "HTTP/1.1 403*"
check wrong-code [fetch $port "GET /?code=AAAAAAAA HTTP/1.1\r\nHost: x\r\n\r\n"] "HTTP/1.1 403*"
set page [fetch $port "GET /?code=$code HTTP/1.1\r\nHost: x\r\n\r\n"]
check page $page "HTTP/1.1 200*name=\"wifi\" type=\"password\"*name=\"name\" type=\"text\"*"
# The first phone owns the page: another address gets no page.
check other-phone [fetch $port "GET /?code=$code HTTP/1.1\r\nHost: x\r\n\r\n" 127.0.0.2] "HTTP/1.1 403*"
set body "wifi=p%40ss+word&key=sk-123&name=caf%C3%A9&other=x"
set done [fetch $port "POST /?code=$code HTTP/1.1\r\nHost: x\r\nContent-Length: [string length $body]\r\n\r\n$body"]
check sent $done "HTTP/1.1 200*Sent*"
check fields $::seen [list {field wifi {p@ss word}} {field key sk-123} [list field name café] done]
::workshop::pair::stop
check closed [catch {socket 127.0.0.1 $port}] 1
puts [expr {$fails ? "FAILED $fails" : "all passed"}]
exit [expr {$fails > 0}]
