# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The test app of the stack tests (docs/dev/linux-stacks.md). It runs in
# ztk in a guest of tools/stacks.tcl, on the server of the stack, and
# writes one line for each check to stdout: `result NAME pass|fail|skip
# DETAIL`. The environment gives the inputs:
#   STACK_SCALE      the scale of the server (1 or 2)
#   STACK_GOLDEN     the folder of golden-1.png and golden-2.png
#   STACK_OUT        the folder for the pictures of this run
#   STACK_TAG        the name of this run, for the files of STACK_OUT
#   STACK_CLIP_GET   a sh command that prints the clipboard
#   STACK_CLIP_SET   a sh command that sets the clipboard from its input
#   STACK_FRAMES     the count of frames (default 20)
# The run needs `--allow file,exec`.

proc env {name {def ""}} {
    if {[info exists ::env($name)]} {return $::env($name)}
    return $def
}
proc result {name state detail} {
    puts "result $name $state $detail"
    flush stdout
}

set scale [env STACK_SCALE 1]
set frames [env STACK_FRAMES 20]
set out [env STACK_OUT /tmp]
set tag [env STACK_TAG run]

# The scene: shapes only, with no text, so the picture does not depend on
# the fonts of the stack. The label below it has text for the eye.
wm title . "ztk stack test"
canvas .c -width 200 -height 120 -background #f4f1ea -highlightthickness 0
.c create rectangle 10 10 90 70 -fill #2f6db5 -outline #10243d -width 2 -tags box
.c create oval 110 20 190 100 -fill #d9822b -outline ""
.c create line 10 110 190 80 -fill #1d1d1d -width 3
.c create polygon 30 80 60 115 90 80 -fill #3a9d5d
label .l -text "ztk on [env STACK_NAME linux]"
pack .c .l
update

# 1. Frames: each change of the fill draws a new frame, and the picture of
# the canvas changes with it.
set ok 0
set last ""
set t0 [clock microseconds]
for {set i 0} {$i < $frames} {incr i} {
    .c itemconfigure box -fill [expr {$i % 2 ? "#2f6db5" : "#b52f4a"}]
    update
    set png [ztk::snapshot .c]
    if {$png ne $last} {incr ok}
    set last $png
}
set us [expr {[clock microseconds] - $t0}]
.c itemconfigure box -fill #2f6db5
update
if {$ok == $frames} {
    result frames pass "$frames frames, [expr {$us / $frames / 1000.0}] ms each"
} else {
    result frames fail "$ok of $frames frames changed"
}

# 2. The picture against the golden of the scale, with a tolerance: at
# most 1% of the pixels differ by more than 48 in a channel.
set png [ztk::snapshot .c]
set f [open $out/$tag.png wb]
puts -nonewline $f [binary decode base64 $png]
close $f
set img [image create photo -data $png]
set w [image width $img]
set h [image height $img]
set gfile [env STACK_GOLDEN]/golden-$scale.png
if {![file exists $gfile]} {
    result golden skip "no $gfile; the picture is $out/$tag.png"
} else {
    set gold [image create photo -file $gfile]
    if {[image width $gold] != $w || [image height $gold] != $h} {
        result golden fail "size ${w}x$h, golden [image width $gold]x[image height $gold]"
    } else {
        set bad 0
        set a [$img data]
        set b [$gold data]
        for {set y 0} {$y < $h} {incr y} {
            set ra [lindex $a $y]
            set rb [lindex $b $y]
            for {set x 0} {$x < $w} {incr x} {
                scan [lindex $ra $x] #%2x%2x%2x r1 g1 b1
                scan [lindex $rb $x] #%2x%2x%2x r2 g2 b2
                if {abs($r1 - $r2) > 48 || abs($g1 - $g2) > 48 || abs($b1 - $b2) > 48} {incr bad}
            }
        }
        set pct [expr {100.0 * $bad / ($w * $h)}]
        if {$pct <= 1.0} {
            result golden pass "[format %.2f $pct]% of pixels differ"
        } else {
            result golden fail "[format %.2f $pct]% of pixels differ; the picture is $tag.png"
        }
    }
}

# 3. The scale: the picture has the device pixels of the canvas.
set lw [winfo width .c]
set lh [winfo height .c]
if {$w == 200 * $scale && $h == 120 * $scale} {
    result scale pass "scale $scale: ${w}x$h device pixels for 200x120"
} else {
    result scale fail "scale $scale: ${w}x$h device pixels for 200x120 (winfo ${lw}x$lh)"
}

# 4. The cursor: a named cursor, then none, then the default.
if {[catch {
    . configure -cursor watch
    update
    . configure -cursor none
    update
    . configure -cursor ""
    update
} err]} {
    result cursor fail $err
} else {
    result cursor pass "watch, none, default"
}

# 5. The clipboard, both ways: ztk to a client of the server, and back.
set get [env STACK_CLIP_GET]
set set [env STACK_CLIP_SET]
if {$get eq ""} {
    result clipboard skip "no clipboard tool"
} else {
    focus -force .c
    update
    set token "ztk-[pid]-out"
    clipboard clear
    clipboard append $token
    update
    after 200
    update
    # The tool asks ztk for the text, so ztk runs its events while the
    # tool runs.
    set e1 [catch {
        set ch [open "|sh -c [list "timeout 5 $get 2>&1"]" r]
        fconfigure $ch -blocking 0
        set got ""
        while {![eof $ch]} {
            append got [read $ch]
            update
            after 10
        }
        close $ch
    } got1]
    if {$e1} {set got $got1}
    set token2 "ztk-[pid]-in"
    set e2 [catch {exec sh -c "printf %s $token2 | timeout 5 $set >/dev/null 2>&1" 2>@1} msg]
    after 300
    update
    set e3 [catch {clipboard get} got2]
    if {!$e1 && $got eq $token && !$e2 && !$e3 && $got2 eq $token2} {
        result clipboard pass "out and in"
    } elseif {[regexp -nocase {seat} "$got $msg"]} {
        # A headless server with no keyboard gives no focus, and a
        # Wayland client sets the clipboard only with the serial of an
        # input event.
        result clipboard skip "the server has no seat with a keyboard: [string range [string trim $got] 0 80]"
    } else {
        set why {}
        if {$e1 || $got ne $token} {lappend why "out: [string range $got 0 80]"}
        if {$e2} {lappend why "set: [string range $msg 0 80]"}
        if {$e3 || $got2 ne $token2} {lappend why "in: [string range $got2 0 80]"}
        result clipboard fail [join $why "; "]
    }
}
exit 0
