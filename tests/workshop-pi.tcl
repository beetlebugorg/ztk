# The test of the Workshop with only the capabilities of the board:
# clock, event, socket, and channels, with no file, exec, or env. The
# store is a fake tclos::store in memory, as the board gives it. A call
# of the model goes through ztcl::ai with the key of the settings of the
# store, and with no other key. The flow is the first boot: the setup,
# the key, the models, the first prompt, the grant, a run that keeps the
# program in the store, and a second run from the store.
# Run: tests/workshop-pi.sh (a bundle: the ztk program always adds file)
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set fails 0
proc check {name got want} {
    if {$got ne $want} { puts "FAIL $name: got [list $got], want [list $want]"; incr ::fails } else { puts "ok   $name" }
}
proc wait {ms} { after $ms {set ::w 1}; vwait ::w }

check no-file [catch {file mkdir [file join [pwd] .workshop-pi-no]}] 1
check no-env [catch {set ::env(HOME)}] 1
check no-exec [catch {exec true}] 1

# tclos::store of the board: names, get, put, and delete on a dict.
namespace eval ::tclos {}
set ::store {}
proc ::tclos::store {sub args} {
    switch -- $sub {
        names {
            set out {}
            foreach k [dict keys $::store] { if {[string match "[lindex $args 0]*" $k]} { lappend out $k } }
            return $out
        }
        get {
            if {![dict exists $::store [lindex $args 0]]} { return -code error "no such entry" }
            return [dict get $::store [lindex $args 0]]
        }
        put { dict set ::store [lindex $args 0] [lindex $args 1]; return }
        delete { dict unset ::store [lindex $args 0]; return }
    }
}

# tclos::wifi of the board: no network at the first boot. A join with
# the password "right" comes up after two looks at the status; any
# other password fails. The test keeps each password it gets, to check
# that the Workshop keeps none.
set ::wifi {state off}
set ::wifi_pw {}
proc ::tclos::wifi {sub args} {
    switch -- $sub {
        status {
            if {[dict get $::wifi state] eq "joining" && [incr ::wifi_n -1] <= 0} {
                if {$::wifi_try eq "right"} {
                    set ::wifi [list state up ssid [dict get $::wifi ssid] ip 192.168.1.20 rssi -50]
                } else {
                    set ::wifi {state failed why "wrong password"}
                }
            }
            return $::wifi
        }
        scan { return {{ssid home rssi -48 secure 1} {ssid cafe rssi -75 secure 0}} }
        join {
            lassign $args ssid pw
            lappend ::wifi_pw $pw
            set ::wifi_try $pw
            set ::wifi_n 2
            set ::wifi [list state joining ssid $ssid]
            return
        }
        forget { set ::wifi {state off}; return }
        ap {
            set args [lassign $args op]
            switch -- $op {
                start { set ::ap [list on 1 ssid [lindex $args 0]]; return 192.168.4.1 }
                status { return [list clients 0] }
                stop { dict set ::ap on 0; return }
            }
        }
    }
}

set here [file dirname [file normalize [info script]]]
set argv {}
# In the bundle the folder of the Workshop is next to this script.
set main [file join $here workshop main.tcl]
if {![file exists $main]} { set main [file join $here .. examples workshop main.tcl] }
source $main
wm geometry . 800x480
update

# The calls of the model: each one gives the key that it had.
set ::keys {}
# The program keeps a note in its store and reads it back.
set ::program {set f [open notes/a.txt w]
puts -nonewline $f "dot é"
close $f
set f [open notes/a.txt]
set t [read $f]
close $f
set ::out [list $t [glob notes/*] [file exists notes/a.txt] [file size notes/a.txt] [catch {open ../../settings}] [catch {open /etc/passwd}]]
label .l -text $t
pack .l}
proc ::ztcl::ai::models {args} { lappend ::keys [dict get $args -key]; return {model-a model-b} }
# ::fail makes the next calls fail: {CODE MESSAGE}, or hang for no answer.
set ::fail ""
set ::calls 0
proc ::ztcl::ai::stream {args} {
    set o [lrange $args 0 end-1]
    lappend ::keys [dict get $o -key]
    set cb [dict get $o -command]
    incr ::calls
    if {$::fail eq "hang"} { return ai-hang }
    if {$::fail ne ""} {
        after 0 [list {*}$cb error {*}$::fail]
        return ai-fail
    }
    set text "Here it is.\n```json\n{\"name\":\"dot\",\"services\":{\"display\":{},\"store\":{}}}\n```\n```tcl\n$::program\n```"
    after 0 [list {*}$cb text $text]
    after 0 [list {*}$cb done $text]
    return
}

# The first step is the setup with a phone: the board starts its own
# network. With no phone, the Wi-Fi on the screen comes next, with Bit
# and no model.
check first-screen $::workshop::ui::screen pair
check pair-ap-on [dict get $::ap on] 1
check pair-ap-ssid [string match setup-* [dict get $::ap ssid]] 1
# No phone comes: the setup asks on the screen, as when the page closes.
::workshop::ui::pairDone screen
check pair-ap-off [dict get $::ap on] 0
check wifi-screen $::workshop::ui::screen wifi
check bit-on-wifi [winfo ismapped .face] 1
check wifi-list [.wifi.list get 0 end] [list "home  ·  strong  🔒" "cafe  ·  weak"]
check wifi-no-model [llength $::keys] 0
.wifi.list selection clear 0 end
.wifi.list selection set 0
::workshop::ui::wifiPicked
.wifi.pw insert 0 wrong
::workshop::ui::wifiJoin
check wifi-pw-cleared [.wifi.pw get] ""
wait 1500
check wifi-failed [string match "That didn't work: wrong password*" [.wifi.note cget -text]] 1
check wifi-still $::workshop::ui::screen wifi
.wifi.pw insert 0 right
::workshop::ui::wifiJoin
wait 3000
check wifi-up [dict get $::wifi state] up
check wifi-passwords $::wifi_pw {wrong right}
check wifi-pw-nowhere [expr {[string first right $::store] < 0}] 1
check second-screen $::workshop::ui::screen setup
.setup.key insert 0 sk-board-key
::workshop::ui::saveSetup
check models [.setup.model cget -values] {model-a model-b}
.setup.model set model-b
::workshop::ui::saveSetup
check chat $::workshop::ui::screen chat
check first-prompt [string trim [.chat.log get 1.0 end]] "What do you want to build?"
check key-field-empty [.setup.key get] ""
check key-in-store [dict get $::store settings] [dict get $::store settings]
check key-stored [string match *sk-board-key* [encoding convertfrom utf-8 [dict get $::store settings]]] 1

set ::workshop::run::trial_ms 200
.chat.in.e insert 0 "a dot"
::workshop::ui::send
wait 300
check grant $::workshop::ui::screen grant
::workshop::ui::grantDone 1
wait 500
check kept [::workshop::store::good dot] 1
check run-screen $::workshop::ui::screen run
set c [::workshop::run::running]
check child-window [$c eval {list [winfo ismapped .l] [.l cget -text]}] [list 1 "dot é"]
check child-store [$c eval {set ::out}] [list "dot é" notes/a.txt 1 6 1 1]
check data-key [encoding convertfrom utf-8 [dict get $::store programs/dot/data/notes/a.txt]] "dot é"
check program-in-store [expr {"programs/dot/v1/main.tcl" in [dict keys $::store]}] 1
check keys $::keys {sk-board-key sk-board-key}

# The saved program runs again from the store, with no call of the
# model, as after a restart of the board.
::workshop::ui::stopRun
::workshop::run::stop
array unset ::workshop::run::state
.programs.l selection clear 0 end
.programs.l selection set 0
check listed [::workshop::ui::selected] dot
::workshop::ui::runSelected
wait 300
set c [::workshop::run::running]
check rerun-window [$c eval {.l cget -text}] "dot é"
check rerun-no-model [llength $::keys] 2
::workshop::ui::stopRun

# The failures of a call of the model: each one gives a clear text on
# the strip with Retry, and no text on the screen has the key.
proc screen {} {
    return "[.chat.log get 1.0 end] [.chat.status cget -text] [.setup.note cget -text] [.setup.key get]"
}
set ::workshop::session::timeout_ms 300
foreach {name fail want} {
    offline {{AI NET} {couldn't open socket: connection refused}} "*can't reach the network*Retry*"
    dns {{AI NET} {couldn't open socket: host is unreachable (Name or service not known)}} "*name lookup failed*Retry*"
    tls {{AI NET} {TLS handshake failed: bad record (sk-board-key)}} "*secure connection*Retry*"
    key {{AI HTTP 401 authentication_error {invalid x-api-key sk-board-key}} {invalid x-api-key sk-board-key}} "*key was refused*Settings*"
    rate {{AI HTTP 429 rate_limit_error {Slow down.}} {Slow down.}} "*Too many requests*Retry*"
    busy {{AI HTTP 529 overloaded_error {Overloaded}} Overloaded} "*busy*Retry*"
    timeout hang "*too long*Retry*"
} {
    ::workshop::ui::show chat
    set ::fail $fail
    .chat.in.e insert 0 "a dot again"
    ::workshop::ui::send
    wait 500
    check $name-text [string match $want [.chat.status cget -text]] 1
    check $name-retry [winfo ismapped .chat.retry] 1
    check $name-settings [winfo ismapped .chat.settings] [expr {$name eq "key"}]
    check $name-no-key [string first sk-board-key [screen]] -1
    check $name-idle $::workshop::session::busy 0
    # Retry sends the same request again; this time it works.
    set ::fail ""
    set before $::calls
    .chat.retry invoke
    wait 300
    check $name-resent [expr {$::calls - $before}] 1
    check $name-strip-clear [winfo ismapped .chat.retry] 0
    if {$::workshop::ui::screen eq "grant"} { ::workshop::ui::grantDone 1; wait 300 }
    ::workshop::ui::stopRun
}
# A late answer of a call that timed out is dropped.
check late-dropped [::workshop::session::Got 1 text late] ""

# The list of the models on the setup screen, with a key that is refused.
proc ::ztcl::ai::models {args} { return -code error -errorcode {AI HTTP 401 authentication_error {bad sk-board-key}} "bad sk-board-key" }
::workshop::ui::show setup
.setup.key insert 0 sk-board-key
::workshop::ui::listModels
check models-key-text [string match "*key was refused*" [.setup.note cget -text]] 1
.setup.key delete 0 end
check models-no-key [string first sk-board-key [screen]] -1

if {$fails} { puts "$fails failed"; exit 1 }
puts "all passed"
exit 0
