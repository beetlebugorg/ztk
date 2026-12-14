# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# `.w devtools call` and `.w devtools on` with the Chromium engine
# (ztk#1898): a method with its result as a Tcl value, an error, a call
# with -command, an event, and a screenshot of the page.
# Run it with the Chromium package:
#   ztk --headless --clock real --allow chromium tests/webview/chromium-devtools.tcl
set pass 0
set fail 0
proc check {what ok} {
    if {[uplevel 1 [list expr $ok]]} {incr ::pass} else {incr ::fail; puts "FAIL: $what"}
}
# Waits for a value of the global VAR, which a blocking call can set
# first.
proc wait {var ms} {
    if {[info exists $var]} return
    set id [after $ms [list set $var timeout]]
    vwait $var
    after cancel $id
}

ztk::webview .w -engine chromium -width 300 -height 200
pack .w
bind .w <<WebviewLoaded>> {set ::loaded 1}
.w html {<p id=p>devtools</p>}
wait ::loaded 15000

set r [.w devtools call Runtime.evaluate {{"expression": "6 * 7", "returnByValue": true}}]
check "the result of Runtime.evaluate: $r" {[dict get $r result value] == 42}
check "the type in the result" {[dict get $r result type] eq "number"}

set ok [catch {.w devtools call Nope.method} msg opts]
check "an unknown method is an error: $msg" {$ok && [dict get $opts -errorcode] eq {ZTK WEBVIEW DEVTOOLS}}
check "the message of the error: $msg" {[string match *Nope.method* $msg]}

.w devtools call -command {set ::later} Runtime.evaluate {{"expression": "'x' + 'y'", "returnByValue": true}}
wait ::later 10000
check "-command gets the result: $::later" {[dict get $::later result value] eq "xy"}

.w devtools call -errorcommand {set ::bad} Nope.again
wait ::bad 10000
check "-errorcommand gets the message: $::bad" {[string match *Nope.again* $::bad]}

.w devtools on Runtime.consoleAPICalled {set ::console}
check "devtools on gives the script" {[.w devtools on Runtime.consoleAPICalled] eq {set ::console}}
.w devtools call Runtime.enable
.w eval {console.log("from the page")}
wait ::console 10000
check "the event of console.log: $::console" {[dict get $::console type] eq "log" && [dict get [lindex [dict get $::console args] 0] value] eq "from the page"}
.w devtools on Runtime.consoleAPICalled {}
check "devtools on with an empty script" {[.w devtools on Runtime.consoleAPICalled] eq ""}

set shot [.w devtools call Page.captureScreenshot {{"format": "png"}}]
check "a screenshot in PNG" {[string match iVBOR* [dict get $shot data]]}

check "bad JSON of the parameters" {[catch {.w devtools call Runtime.evaluate {[1}} m o] && [dict get $o -errorcode] eq {ZTK WEBVIEW JSON}}
check "parameters that are no object" {[catch {.w devtools call Runtime.evaluate {[1]}}]}
check "a bad word" {[catch {.w devtools nope}]}

ztk::webview .s -engine system -width 50 -height 50
pack .s
check "the engine of the system has no DevTools Protocol" {[catch {.s devtools call Runtime.enable} m o] && [dict get $o -errorcode] eq {ZTK WEBVIEW UNSUPPORTED}}
destroy .s .w
puts "engine: chromium"
puts "webview devtools: $pass pass, $fail fail"
exit
