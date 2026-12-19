# The test of the phone setup of the Workshop (lib/pairscreen.tcl) with
# a fake tclos::wifi: the first run shows the pairing screen, a phone
# sends the home Wi-Fi and the key through the page, the board stops its
# network and joins, and the setup goes on with the key. A failed
# network gives the setup on the screen.
# Run: ztk --headless --allow interp,file,channels,event,package,clock,env,socket,random tests/workshop-pairscreen.tcl
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set here [file dirname [file normalize [info script]]]
set data [file join [pwd] .workshop-pairscreen-[clock clicks]]
set argv [list -dir $data]
set fails 0
proc check {name got want} {
    if {![string match $want $got]} { puts "FAIL $name: got [list $got], want [list $want]"; incr ::fails } else { puts "ok   $name" }
}
proc wait {ms} { after $ms {set ::w 1}; vwait ::w }

# The fake network of the board.
set ::wifi {state down ap off clients 0 joined {}}
set ::wifi_fail 0
namespace eval ::tclos {}
proc ::tclos::wifi {cmd args} {
    switch -- $cmd {
        status { return [dict create state [dict get $::wifi state]] }
        join {
            dict set ::wifi joined $args
            dict set ::wifi state [expr {$::wifi_fail ? "failed" : "up"}]
        }
        ap {
            switch -- [lindex $args 0] {
                start { dict set ::wifi ap [lrange $args 1 2]; return 127.0.0.1 }
                status { return [dict create clients [dict get $::wifi clients]] }
                stop { dict set ::wifi ap off }
            }
        }
    }
}
namespace eval ::workshop::pairscreen { variable port 0 }
set ::workshop::pairscreen::port [expr {20000 + [clock clicks] % 20000}]
source [file join $here .. examples workshop main.tcl]
wm geometry . 800x480
update

check first-screen $::workshop::ui::screen pair
set ap [dict get $::wifi ap]
check ssid [lindex $ap 0] setup-????-????
check ap-password [string length [lindex $ap 1]] 20
dict set ::wifi clients 1
wait 1200
check step-2 $::workshop::pairscreen::step 2

proc post {body} {
    set s [socket 127.0.0.1 $::workshop::pairscreen::port]
    fconfigure $s -translation binary -blocking 0
    puts -nonewline $s "POST /?code=[dict get $::workshop::pairscreen::sec code] HTTP/1.1\r\nHost: x\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: [string length $body]\r\n\r\n$body"
    flush $s
    set ::got ""
    fileevent $s readable [list apply {{s} { append ::got [read $s]; if {[eof $s]} { close $s; set ::done 1 } }} $s]
    after 5000 {set ::done 1}
    vwait ::done
    return $::got
}
check post [lindex [split [post "ssid=Home+Net&wifi=pa%26ss&key=sk-phone"] "\r"] 0] {HTTP/1.? 200*}
wait 2500
check joined [dict get $::wifi joined] {{Home Net} pa&ss}
check ap-off [dict get $::wifi ap] off
check key [::workshop::store::setting key] sk-phone
check no-secrets-kept $::workshop::pairscreen::got {}
check after-join $::workshop::ui::screen setup

# A board whose network will not start: the setup on the screen.
::workshop::ui::show chat
rename ::tclos::wifi ::tclos::wifi_ok
proc ::tclos::wifi {cmd args} { if {$cmd eq "ap" && [lindex $args 0] eq "start"} { error busy }; ::tclos::wifi_ok $cmd {*}$args }
::workshop::ui::pairStart
update
check fallback $::workshop::ui::screen wifi

# After the setup: the key from a phone on the home Wi-Fi.
rename ::tclos::wifi {}
rename ::tclos::wifi_ok ::tclos::wifi
dict set ::wifi addr 127.0.0.1
rename ::tclos::wifi ::tclos::wifi_home
proc ::tclos::wifi {cmd args} {
    if {$cmd eq "status"} { return [dict create state up ssid Home ip [dict get $::wifi addr]] }
    ::tclos::wifi_home $cmd {*}$args
}
::workshop::ui::show setup
dict set ::wifi ap off
::workshop::ui::phoneStart
update
check home-screen $::workshop::ui::screen pair
check home-step $::workshop::pairscreen::step 2
check home-no-ap [dict get $::wifi ap] off
check home-post [lindex [split [post "key=sk-home"] "\r"] 0] {HTTP/1.? 200*}
wait 800
check home-key [::workshop::store::setting key] sk-home
check home-back $::workshop::ui::screen setup
check home-closed $::workshop::pair::server {}
check no-poll-left [lsearch -all -inline [lmap a [after info] {lindex [after info $a] 0}] *pairscreen::watch*] {}

file delete -force $data
puts [expr {$fails ? "$fails failed" : "all passed"}]
exit [expr {$fails > 0}]
