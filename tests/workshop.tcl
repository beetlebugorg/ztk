# The tests of the Workshop (examples/workshop) with a fake model: the
# parse of an answer, a bad answer sent back, an error of a run sent
# back with its stack, the grants, the keep of a version after its trial,
# the confinement of the store, and the key kept out of the messages.
# Run: ztk --headless --allow interp,file,channels,event,package tests/workshop.tcl
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set here [file dirname [file normalize [info script]]]
source [file join $here .. examples workshop lib load.tcl]

set fails 0
proc check {name got want} {
    if {$got ne $want} { puts "FAIL $name: got [list $got], want [list $want]"; incr ::fails } else { puts "ok   $name" }
}

proc answer {manifest main} { return "Here it is.\n\n```json\n$manifest\n```\n\n```tcl\n$main\n```\n" }

# proto
set a [::workshop::proto::parse [answer {{"name":"hi","services":{"display":{}}}} {label .l -text hi; pack .l}]]
check parse-name [dict get $a manifest name] hi
check parse-main [dict get $a main] {label .l -text hi; pack .l}
check parse-two-json [catch {::workshop::proto::parse "```json\n{}\n```\n```json\n{}\n```\n```tcl\nx\n```"} m o][lrange [dict get $o -errorcode] 0 2] {1WORKSHOP ANSWER JSON}
check parse-service [catch {::workshop::proto::parse [answer {{"name":"x","services":{"rocket":{}}}} {}]} m o][lindex [dict get $o -errorcode] 2] 1SERVICE
check parse-name-bad [catch {::workshop::proto::parse [answer {{"name":"Bad Name","services":{}}} {}]}] 1
check parse-incomplete [catch {::workshop::proto::parse [answer {{"name":"x","services":{}}} "proc a \{"]} m o][lindex [dict get $o -errorcode] 2] 1TCL

# The look: a checked icon, a shape that is wrong is dropped, and a
# program with no look gets one from its name.
set lk [::workshop::icon::look [json::json2dict {{"name":"egg-timer","look":{"title":"Egg Timer","color":"#ff8a3d","tagline":"Ding.","icon":[{"circle":[50,50,30],"fill":"#ffffff"},{"rocket":[1]},{"line":[1,2,"x",4]}]}}}]]
check look-title [dict get $lk title] "Egg Timer"
check look-icon [llength [dict get $lk icon]] 1
check look-bad-color [dict get [::workshop::icon::look {name a look {color red}}] color] [dict get [::workshop::icon::fallback a] color]
check look-fallback [dict get [::workshop::icon::look {name kitchen-timer}] color] #ff8a3d
check look-fallback-title [dict get [::workshop::icon::look {name plant-water}] title] "Plant Water"

# the store
set dir [file join [pwd] .workshop-test-[clock clicks]]
file delete -force $dir
::workshop::store::init $dir
check unconfigured [::workshop::store::configured] 0
::workshop::store::setSettings key sk-test-secret model test-model
check configured [::workshop::store::configured] 1

# The fake model answers from a queue, and keeps each request.
set ::queue {}
set ::seen {}
proc fake {messages} {
    lappend ::seen $messages
    set a [lindex $::queue 0]
    set ::queue [lrange $::queue 1 end]
    return $a
}
set ::workshop::ai::fake fake
set ::workshop::run::trial_ms 200
set ::events {}
proc view {args} { lappend ::events $args; if {[lindex $args 0] eq "grant"} { after 0 [list ::workshop::session::granted [lindex $args 1] [concat {*}[lmap s [lindex $args 2] {list $s 1}]]] } }
set ::workshop::session::view view
set ::workshop::session::services_md "SERVICES"
frame .host -container 1 -width 200 -height 100
pack .host
update
set ::workshop::session::host .host

proc waitFor {pattern {ms 3000}} {
    set end [expr {[clock milliseconds] + $ms}]
    while {[clock milliseconds] < $end} {
        foreach e $::events { if {[string match $pattern $e]} { return 1 } }
        after 20 {set ::tick 1}; vwait ::tick
    }
    return 0
}

# 1. A bad answer, then a version that fails at run time, then one that works.
set ::queue [list \
    "no code here" \
    [answer {{"name":"counter","services":{"display":{},"store":{"scope":"own"}}}} {error "boom here"}] \
    [answer {{"name":"counter","services":{"display":{},"store":{"scope":"own"}}}} {set f [open n.txt w]; puts $f 1; close $f; label .l -text [glob *]; pack .l}]]
::workshop::session::ask "a counter"
check kept [waitFor {ran counter 2 ok*}] 1
check bad-answer-back [string match "*cannot be used*" [lindex [lindex $::seen 1] end 1]] 1
check run-error-back [string match "*boom here*Stack:*" [lindex [lindex $::seen 2] end 1]] 1
check good [::workshop::store::good counter] 2
check trial-1-dropped [::workshop::store::state counter trial] ""
check store-file [file exists [file join $dir programs counter data n.txt]] 1
check grants [::workshop::store::state counter grants] {display 1 store 1}
check programs [::workshop::store::programs] counter

# 2. The store stays in the folder of the program; a denied service fails with SVC DENIED.
set ::events {}
set ::queue [list [answer {{"name":"escape","services":{}}} {open ../../settings r}]]
::workshop::session::ask "read the settings"
check denied [waitFor {ran escape 1 error*not granted*}] 1
# The error goes back to the model, which has no more answers: wait
# until the retries give up, so no send of this part is counted later.
check denied-settled [waitFor {status*still fails after 3 tries*}] 1
set ::events {}
set ::queue [list [answer {{"name":"escape2","services":{"store":{}}}} {open ../../settings r}]]
::workshop::session::ask "read the settings"
check confined [waitFor {ran escape2 1 error*outside the folder*}] 1
check confined-settled [waitFor {status*still fails after 3 tries*}] 1

# 3. Three failures in a row stop the retries.
set ::events {}
set ::queue [lrepeat 4 "still no code"]
set before [llength $::seen]
::workshop::session::ask "anything"
check gives-up [waitFor {status*still fails after 3 tries*}] 1
check sends [expr {[llength $::seen] - $before}] 4

# 4. The key is never in a message to the model.
check no-key [string first sk-test-secret $::seen] -1

::workshop::run::stop
file delete -force $dir

# 5. The store of the board: a fake tclos::store of names and values.
namespace eval ::tclos {}
set ::kv {}
proc ::tclos::store {sub args} {
    switch -- $sub {
        names { set p [lindex $args 0]; return [lsort [lmap k [dict keys $::kv] {expr {[string match $p* $k] ? $k : [continue]}}]] }
        get { if {![dict exists $::kv [lindex $args 0]]} { error "no file" }; return [dict get $::kv [lindex $args 0]] }
        put { dict set ::kv [lindex $args 0] [lindex $args 1]; return "" }
        delete { dict unset ::kv [lindex $args 0]; return "" }
    }
}
::workshop::store::init -tclos
::workshop::store::setSettings key k1 model m1
check kv-configured [::workshop::store::configured] 1
set n [::workshop::store::addVersion pad [::workshop::proto::parse [answer {{"name":"pad","services":{}}} {set x é}]] "a pad"]
check kv-version $n 1
check kv-next [::workshop::store::addVersion pad [::workshop::proto::parse [answer {{"name":"pad","services":{}}} {set x 2}]] "a pad"] 2
::workshop::store::keep pad 2
check kv-programs [::workshop::store::programs] pad
check kv-main [dict get [::workshop::store::version pad 1] main] {set x é}
::workshop::store::delete pad
check kv-deleted [dict keys $::kv] settings
puts "[expr {$fails ? "FAILED $fails" : "all passed"}]"
exit [expr {$fails > 0}]
