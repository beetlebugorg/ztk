# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the layers of the web build (ztk#1397) in a headless Chromium
# with ztcl::browser. The page tests/web-windows.html has a ztk app in a
# frame of 320 by 200 CSS pixels with overflow: hidden. The test opens,
# one at a time, a tk_chooseColor dialog that is larger than the frame,
# a menu at the bottom edge of the frame, and the list of a combobox at
# the bottom right corner of the frame. For each one, it checks that a
# point of the window outside the frame shows the canvas of the layer
# with an opaque pixel of the window, and that a click on the window
# works. It checks too that the canvas of "." stays in the frame.
# The script serves zig-out/web and the page on the loopback address.
# Use: ztcl --allow file,channels,socket,package,clock,event,exec --tclsh tests/web-windows.tcl
#      (after: zig build wasm)
# Exit status: 0 pass, 1 fail, 77 when ztcl::browser, the build, or JSPI is missing.

set root [file dirname [file dirname [file normalize [info script]]]]
if {[catch {package require ztcl::browser}]} {
    puts "SKIP: this ztcl has no ztcl::browser"
    exit 77
}
set web [file join $root zig-out web]
if {![file exists [file join $web ztk.wasm]]} {
    puts "SKIP: build the web files first: zig build wasm"
    exit 77
}

# ---- The server ----
set types {.html text/html .js text/javascript .mjs text/javascript .wasm application/wasm .ttf font/ttf .css text/css .json application/json}
proc serve {chan addr port} {
    fconfigure $chan -translation crlf -blocking 1
    gets $chan line
    while {[gets $chan h] > 0} {}
    set path [lindex [split [lindex $line 1] ?] 0]
    if {$path eq "/web-windows.html"} {
        set file [file join $::root tests web-windows.html]
    } else {
        set file [file join $::web [string trimleft $path /]]
    }
    fconfigure $chan -translation binary
    if {[string first .. $path] >= 0 || ![file isfile $file]} {
        puts -nonewline $chan "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        close $chan
        return
    }
    set f [open $file rb]
    set body [read $f]
    close $f
    set type application/octet-stream
    set ext [file extension $file]
    if {[dict exists $::types $ext]} { set type [dict get $::types $ext] }
    puts -nonewline $chan "HTTP/1.1 200 OK\r\nContent-Type: $type\r\nContent-Length: [string length $body]\r\nConnection: close\r\n\r\n"
    puts -nonewline $chan $body
    close $chan
}
set srv [socket -server serve -myaddr 127.0.0.1 0]
set base http://127.0.0.1:[lindex [fconfigure $srv -sockname] 2]

# ---- Helpers ----
set failed 0
# Checks a condition, an expression in the caller.
proc check {cond what} {
    set ok [uplevel 1 [list expr $cond]]
    puts "[expr {$ok ? "ok" : "FAIL"}]: $what"
    if {!$ok} { incr ::failed }
}
proc js {expr} { ztcl::browser eval $::p $expr }
proc tcl {script} { js "T.tcl([ztcl::json encode -schema string $script])" }
# Waits until the JavaScript expression is true, and gives its last value.
proc until {expr {ms 4000}} {
    for {set t 0} {$t < $ms} {incr t 50} {
        set v [js $expr]
        if {$v eq "true"} { return $v }
        ztcl::browser wait 50
    }
    return $v
}
# A click at a point of the page. ztcl::browser clicks only a target
# (a selector or a text), so the test uses its mouse helper.
proc clickAt {x y} {
    ztcl::browser::Mouse $::p mouseMoved $x $y
    ztcl::browser::Mouse $::p mousePressed $x $y
    ztcl::browser::Mouse $::p mouseReleased $x $y
}
proc rect {r} { list [dict get $r left] [dict get $r top] [dict get $r right] [dict get $r bottom] }
# The page point of the center of a widget: its root place in the window of "." plus the place of the canvas.
proc center {w} {
    lassign [tcl "list \[winfo rootx $w\] \[winfo rooty $w\] \[winfo width $w\] \[winfo height $w\]"] x y ww hh
    lassign [rect [js T.main()]] cx cy
    list [expr {$cx + $x + $ww / 2.0}] [expr {$cy + $y + $hh / 2.0}]
}
proc opaque {px} { expr {[llength $px] == 4 && [lindex $px 3] == 255} }
proc pixel {x y} { js "T.pixel($x, $y)" }
# With ZTK_SHOTS=DIR, a screenshot of each case goes to DIR.
proc shot {name} {
    if {![info exists ::env(ZTK_SHOTS)]} return
    file mkdir $::env(ZTK_SHOTS)
    ztcl::browser shot $::p [file join $::env(ZTK_SHOTS) $name.png]
}

try {
    set p [ztcl::browser open $base/web-windows.html -size 1000x760]
    if {[until {window.ready !== undefined} 20000] ne "true"} { error "the page did not start" }
    if {![js {window.ready.ok}]} { error "the app did not start: [js {window.ready.error}]" }
    if {[js {window.ready.jspi}] ne "true"} {
        puts "SKIP: the browser has no JavaScript Promise Integration"
        exit 77
    }
    lassign [rect [js T.frame()]] fl ft fr fb
    check {[rect [js T.main()]] eq [list $fl $ft $fr $fb]} "the canvas of \".\" stays in its frame ([rect [js T.main()]])"

    # A tk_chooseColor dialog that is larger than the frame.
    tcl {after 0 {set ::color [tk_chooseColor -initialcolor #ff0000]}}
    until {T.layers().length === 1}
    ztcl::browser wait 400
    set ls [js T.layers()]
    check {[llength $ls] == 1} "tk_chooseColor has one layer"
    lassign [rect [lindex $ls 0]] dl dt dr db
    check {$dr - $dl > $fr - $fl || $db - $dt > $fb - $ft} "the dialog is larger than the frame ([expr {$dr - $dl}]x[expr {$db - $dt}])"
    # The far corners of the dialog, 3 pixels in, are outside the frame and show the dialog.
    set out 0
    set shown 0
    foreach {x y} [list [expr {$dr - 3}] [expr {$db - 3}] [expr {$dl + 3}] [expr {$dt + 3}]] {
        if {$x >= $fl && $x < $fr && $y >= $ft && $y < $fb} continue
        incr out
        set px [pixel $x $y]
        set inside [pixel [expr {$dl + 3}] [expr {($dt + $db) / 2}]]
        if {[opaque $px] && $px eq $inside} { incr shown }
    }
    check {$out > 0 && $shown == $out} "each far corner of the dialog outside the frame shows the background of the dialog ($shown of $out)"
    shot dialog
    check {[tcl {winfo ismapped .__tk__color.bot.ok}] == 1} "the OK button of the dialog is mapped"
    clickAt {*}[center .__tk__color.bot.ok]
    check {[until {T.tcl("info exists ::color") === "1" && T.layers().length === 0}] eq "true"} "a click on OK closes the dialog and removes its layer"
    check {[tcl {set ::color}] eq "#ff0000"} "the click on OK gives the initial color ([tcl {set ::color}])"

    # A menu posted at the bottom edge of the frame.
    lassign [rect [js T.main()]] cx cy
    tcl "tk_popup .m 20 [expr {int($fb - $ft - 6)}]"
    until {T.pops().length === 1 && T.box(0) !== null}
    ztcl::browser wait 400
    lassign [rect [js T.box(0)]] ml mt mr mb
    check {$mb > $fb + 40} "the menu extends past the bottom edge of the frame ($mb > $fb)"
    set px [pixel [expr {($ml + $mr) / 2}] [expr {$mb - 3}]]
    check {[opaque $px]} "the bottom of the menu outside the frame shows the menu ($px)"
    shot menu
    set rowh [expr {[tcl {.m yposition 5}] - [tcl {.m yposition 4}]}]
    clickAt [expr {($ml + $mr) / 2}] [expr {$mb - 4 - $rowh / 2.0}]
    set ok [until {T.tcl("set ::picked") === "Six"}]
    check {$ok eq "true"} "a click on the last entry, outside the frame, invokes it ([tcl {set ::picked}])"
    until {T.pops().length === 0}

    # The list of a combobox at the bottom right corner of the frame.
    clickAt {*}[center .cb]
    until {T.pops().length === 1 && T.box(0) !== null}
    ztcl::browser wait 400
    lassign [rect [js T.box(0)]] bl bt br bb
    check {$br > $fr && $bb > $fb} "the list extends past the right and the bottom edge of the frame ($br > $fr, $bb > $fb)"
    # The middle of the right edge and of the bottom edge, 3 pixels in: a corner can be round.
    set px [pixel [expr {$br - 3}] [expr {($bt + $bb) / 2}]]
    set py [pixel [expr {($bl + $br) / 2}] [expr {$bb - 3}]]
    check {[opaque $px] && [opaque $py]} "the right and the bottom edge of the list outside the frame show the list ($px, $py)"
    shot list
    clickAt [expr {($bl + $br) / 2}] [expr {($bt + $bb) / 2}]
    set ok [until {T.tcl(".cb get") === "beta"}]
    check {$ok eq "true"} "a click on the middle row selects it ([tcl {.cb get}])"
    check {[until {T.pops().length === 0}] eq "true"} "the list closes and its layer goes away"
    ztcl::browser close $p
} on error {msg opts} {
    puts "FAIL: $msg"
    incr failed
} finally {
    ztcl::browser pool stop
}
exit [expr {$failed ? 1 : 0}]
