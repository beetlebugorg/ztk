# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The contract of ztk::webview (docs/commands/webview.md): the same
# script runs on each backend with a web view, and each line must pass.
# It prints one line for each check and a last line with the counts,
# and exits with 1 when a check fails.
#
#   ztk --allow webview tests/webview/contract.tcl
#
# tests/webview.sh runs it with the headless backend of ztk and the
# engine on: on Linux in a private headless compositor, and on macOS and
# Windows with no compositor.

package require ztcl::json

set pass 0
set fail 0
proc check {name script want} {
    if {[catch {uplevel #0 $script} got opts]} {
        set got "error: $got ([dict get $opts -errorcode])"
    }
    if {$got eq $want} {
        incr ::pass
        puts "ok   $name"
    } else {
        incr ::fail
        puts "FAIL $name: got {$got}, want {$want}"
    }
}
proc waitfor {var {ms 5000}} {
    set id [after $ms [list set $var timeout]]
    vwait $var
    after cancel $id
    return [set $var]
}

set page {<!doctype html><html><head><title>contract</title></head><body>
<p>contract</p>
<script>
window.app = {
  add(a, b) { return Number(a) + Number(b); },
  echo(x) { return x; },
  len(x) { return x.length; },
  later(x) { return new Promise(r => setTimeout(() => r(x), 10)); },
  boom() { throw new Error('boom'); },
};
ztk.on('ping', d => ztk.emit('pong', d));
</script></body></html>}

ztk::webview .w -width 320 -height 240 -html $page
pack .w
bind .w <<WebviewLoaded>> {set ::loaded %d}
bind .w <<WebviewTitle>> {set ::title %d}
puts "engine: [.w engine]"
waitfor ::loaded 20000

check "eval: a number" {.w eval 1+2} 3
check "eval: an object is a dict" {.w eval {({a: 1, b: [1, 2, "x"], c: true, d: null, e: 1.5})}} {a 1 b {1 2 x} c true d {} e 1.5}
check "eval: undefined is empty" {.w eval {void 0}} {}
check "eval: a Promise is awaited" {.w eval {new Promise(r => setTimeout(() => r('later'), 5))}} later
check "eval: a JS error" {.w eval {throw new Error('bad thing')}} {error: bad thing (ZTK WEBVIEW JS)}
check "call: strings in" {.w call app.add 2 3} 5
check "call: -json in" {.w call -json app.echo {{"k":[1,{"z":null}]}}} {k {1 {z {}}}}
check "call: a Promise" {.w call app.later hi} hi
check "call: an error" {.w call app.boom} {error: boom (ZTK WEBVIEW JS)}
check "call: no function" {.w call app.none} {error: app.none is not a function (ZTK WEBVIEW JS)}
check "call: bad JSON" {.w call -json app.echo {{x}}} {error: ztk::webview: bad JSON text "{x}" (ZTK WEBVIEW JSON)}
set odd "héllo   \" \\ \n\t \U1F600 end"
check "call: a string round trip" {expr {[.w call app.echo $::odd] eq $::odd}} 1

.w bind add2 {apply {{a b} {expr {$a + $b}}}}
check "ztk.call: a result" {.w eval {ztk.call('add2', 2, 40)}} 42
.w bind fail {apply {{} {error oops {} {MY CODE}}}}
check "ztk.call: an error rejects" {.w eval {ztk.call('fail').catch(e => e.message + '|' + e.code)}} {oops|MY CODE}
check "ztk.call: no name" {.w eval {ztk.call('nope').catch(e => e.code)}} {ZTK WEBVIEW NONAME}
.w bind -json obj {apply {{} {return {{"x":[true,false]}}}}}
check "ztk.call: a JSON result" {.w eval {ztk.call('obj').then(v => typeof v.x[0])}} boolean
.w bind types {apply {{args} {return $args}}}
check "ztk.call: the values of the page" {.w eval {ztk.call('types', 'a b', 7, 2.5, true, null, [1, [2]], {k: 'v'})}} {{a b} 7 2.5 true {} {1 2} {k v}}
check "bind: the command" {.w bind add2} {apply {{a b} {expr {$a + $b}}}}
.w bind add2 {}
check "bind: removed" {.w eval {ztk.call('add2', 1, 1).catch(e => e.code)}} {ZTK WEBVIEW NONAME}

.w on pong {set ::pong}
.w emit ping hello
check "emit and on" {waitfor ::pong} hello
.w emit -json ping {{"n":[1,2]}}
check "emit -json" {waitfor ::pong} {n {1 2}}

.w eval -command {set ::async} {6 * 7}
check "eval -command" {waitfor ::async} 42
.w eval -errorcommand {set ::err} {throw new Error('async bad')}
check "eval -errorcommand" {waitfor ::err} {async bad}
.w call -command {set ::async} app.later x
check "call -command" {waitfor ::async} x

check "title" {.w title} contract
check "url" {.w url} about:blank

set big [string repeat x 1000000]
check "a value of 1 MB" {.w call app.len $::big} 1000000
check "a result of 1 MB" {string length [.w call app.echo $::big]} 1000000

proc deny {url} { expr {![string match *blocked* $url]} }
.w configure -navigate deny
.w eval {location.href = 'https://example.invalid/blocked'; 1}
after 300 {set ::slept 1}
vwait ::slept
check "-navigate blocks" {string match *blocked* [.w url]} 0

# The page draws into the widget.
unset -nocomplain ::loaded
.w html {<body style="margin:0;background:#cc0000"></body>}
waitfor ::loaded
after 500 {set ::slept 1}
vwait ::slept
update
set img [image create photo -data [ztk::snapshot .w]]
# iOS composites the page in Display P3, and a color can come back one
# step off; each channel may be off by 2.
proc near {got want} {
    foreach g $got w $want {
        if {abs($g - $w) > 2} {return $got}
    }
    return $want
}
# On Android the page shows in a window of its own over the Tk surface,
# so the picture of the widget has no page.
if {[string match android* [.w engine]]} {
    puts "skip the page draws: the page is in a window of its own"
    # tests/android-webview.sh saves a picture of the screen in these 3 s.
    puts "webview shown"
    after 3000 {set ::shown 1}
    vwait ::shown
} else {
    check "the page draws" {near [$::img get 160 120] {204 0 0}} {204 0 0}
}

destroy .w
puts "webview contract: $pass pass, $fail fail"
exit [expr {$fail > 0}]
