# The native host of the games of the Toys page (docs/toys.md), for the
# ztk program on a desktop, Android, and iOS. The site has its own host
# in docs/site/toys.js. A game reads its input only through
# `toy_input NAME STATE`: NAME is left, right, up, down, a, b, or start,
# and STATE is press or release.
#
# An app of one game sources the game and then this file, so the game
# script stays as it is. docs/toys/native/NAME.tcl is the main script of
# the app of each game:
#
#     set here [file dirname [info script]]
#     source [file join $here .. lamplighter.tcl]
#     source [file join $here toyhost.tcl]
#
# This file uses only public commands of Tk and of ztk. When `toy_input`
# exists, ::toyhost::start:
#
# - binds the keys of the site: the arrows or W, A, S, and D move, Space
#   or Z is A, X is B, and Enter is Start;
# - on a touch screen (`tk touchscreen`, or ::toyhost::touch set to 1
#   before the source), keeps the screen in landscape
#   (`wm attributes . -orientation`), makes the game fill the screen
#   (`fit`: the largest `wm attributes . -zoom` at which the game fits
#   inside `tk insets`, with the game in the middle), and places a d-pad,
#   A, B, and Start in the margins beside the game. Each finger gives its
#   own events (<<TouchBegan>>, <<TouchMoved>>, <<TouchEnded>>), so a
#   finger on the d-pad and a tap on A work at the same time. A finger
#   that slides over the d-pad moves its press to the arrow under it;
# - on a touch screen, when the game sets toy(direct) to 1 (it reads
#   taps and drags on its own canvas), sets toy(touch) to 1 for the game,
#   keeps the orientation that the game gives in toy(orient) (landscape,
#   portrait, or any; landscape when unset), and makes the game fill the
#   whole screen inside the insets with no touch buttons. The game may
#   change its layout in a tall window: each <Configure> of `.` fits it
#   again;
# - gives the game its saved state with `toy_restore` and stores
#   toy(save) at each change, in the file toy.save of `tk appdata` (the
#   current folder on a desktop), when the app has the file commands.
#
# A Tk with none of the commands of ztk for a phone (wish) gets the keys
# only.
#
# A press goes to the game when the first holder of a button presses it
# and a release when the last one lets it go, so a key and a finger on
# the same button give one press. toy(sfx) and toy(music) have no sound
# yet.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::toyhost {
    variable keymap {
        Left left Right right Up up Down down
        a left d right w up s down A left D right W up S down
        space a z a Z a x b X b Return start KP_Enter start
    }
    # The holders of each button: the count of the keys and fingers on it.
    variable held
    array set held {}
    # The keys that are down, so that a repeat of a key gives no press.
    variable keys
    array set keys {}
    # The button of each finger.
    variable finger
    array set finger {}
    # 1 for a game that reads touch on its own canvas (toy(direct)).
    variable direct 0
    variable ink {pad #2a3140 key #3b4456 lit #5d6b85 mark #e8ecf4}
}

proc ::toyhost::press {name on} {
    variable held
    set n [expr {[info exists held($name)] ? $held($name) : 0}]
    if {$on} {
        incr n
        set held($name) $n
        if {$n == 1} {::toy_input $name press}
    } elseif {$n > 0} {
        incr n -1
        set held($name) $n
        if {$n == 0} {::toy_input $name release}
    }
}

proc ::toyhost::key {sym on} {
    variable keymap
    variable keys
    if {![dict exists $keymap $sym]} return
    if {$on && [info exists keys($sym)]} return
    if {$on} {set keys($sym) 1} else {
        if {![info exists keys($sym)]} return
        unset keys($sym)
    }
    press [dict get $keymap $sym] $on
}

# The arrow of the d-pad at a point of its canvas, or "".
proc ::toyhost::arrow {c x y} {
    set r [expr {[winfo width $c] / 2.0}]
    set dx [expr {$x - $r}]
    set dy [expr {$y - $r}]
    if {hypot($dx, $dy) < $r * 0.2 || hypot($dx, $dy) > $r * 1.2} {return ""}
    if {abs($dx) > abs($dy)} {
        return [expr {$dx < 0 ? "left" : "right"}]
    }
    return [expr {$dy < 0 ? "up" : "down"}]
}

proc ::toyhost::finger {id name} {
    variable finger
    set old [expr {[info exists finger($id)] ? $finger($id) : ""}]
    if {$old eq $name} return
    if {$old ne ""} {press $old 0}
    if {$name eq ""} {unset -nocomplain finger($id)} else {
        set finger($id) $name
        press $name 1
    }
    lights
}

# The buttons that a finger holds are lit.
proc ::toyhost::lights {} {
    variable finger
    variable ink
    set on {}
    foreach id [array names finger] {lappend on $finger($id)}
    foreach {c names} {.toyhost_pad {left right up down} .toyhost_ab {a b} .toyhost_start {start}} {
        if {![winfo exists $c]} continue
        foreach n $names {
            $c itemconfigure $n -fill [expr {$n in $on ? [dict get $ink lit] : [dict get $ink key]}]
        }
    }
}


# The touch buttons, at the factor k of their size: 1 / the zoom of the
# window, so that they keep their size on the screen.
proc ::toyhost::pad {k} {
    variable ink
    set c .toyhost_pad
    destroy $c
    canvas $c -width [expr {round(150 * $k)}] -height [expr {round(150 * $k)}] -highlightthickness 0 -background [dict get $ink pad]
    $c create oval 4 4 146 146 -fill [dict get $ink pad] -outline [dict get $ink key] -width 2
    foreach {n x0 y0 x1 y1} {up 55 8 95 58 down 55 92 95 142 left 8 55 58 95 right 92 55 142 95} {
        $c create rectangle $x0 $y0 $x1 $y1 -fill [dict get $ink key] -outline "" -tags $n
    }
    foreach {pts} {{75 18 65 36 85 36} {75 132 65 114 85 114} {18 75 36 65 36 85} {132 75 114 65 114 85}} {
        $c create polygon {*}$pts -fill [dict get $ink mark]
    }
    $c scale all 0 0 $k $k
    bind $c <<TouchBegan>> {::toyhost::finger %d [::toyhost::arrow %W %x %y]}
    bind $c <<TouchMoved>> {::toyhost::finger %d [::toyhost::arrow %W %x %y]}
    bind $c <<TouchEnded>> {::toyhost::finger %d ""}
}

proc ::toyhost::buttons {k} {
    variable ink
    set c .toyhost_ab
    destroy $c
    canvas $c -width [expr {round(160 * $k)}] -height [expr {round(110 * $k)}] -highlightthickness 0 -background [dict get $ink pad]
    $c create oval 86 6 154 74 -fill [dict get $ink key] -outline "" -tags a
    $c create oval 8 36 76 104 -fill [dict get $ink key] -outline "" -tags b
    set big [list -size [expr {max(6, round(18 * $k))}] -weight bold]
    $c create text 120 40 -text A -fill [dict get $ink mark] -font $big
    $c create text 42 70 -text B -fill [dict get $ink mark] -font $big
    $c scale all 0 0 $k $k
    # A is the right half of the canvas, B the left half.
    bind $c <<TouchBegan>> {::toyhost::finger %d [expr {%x > [winfo width %W] / 2 ? "a" : "b"}]}
    bind $c <<TouchEnded>> {::toyhost::finger %d ""}
    set s .toyhost_start
    destroy $s
    canvas $s -width [expr {round(72 * $k)}] -height [expr {round(32 * $k)}] -highlightthickness 0 -background [dict get $ink pad]
    $s create rectangle 2 2 70 30 -fill [dict get $ink key] -outline "" -tags start
    $s create text 36 16 -text Start -fill [dict get $ink mark] -font [list -size [expr {max(5, round(11 * $k))}]]
    $s scale all 0 0 $k $k
    bind $s <<TouchBegan>> {::toyhost::finger %d start}
    bind $s <<TouchEnded>> {::toyhost::finger %d ""}
}

# Places the touch buttons in the margins beside the game, inside the
# insets. `place` counts from inside the padding of `.`: the
# margin, so the buttons move back by the padding.
proc ::toyhost::place {k} {
    set i [tk insets .]
    set px [. cget -padx]
    set py [. cget -pady]
    set l [expr {[dict get $i left] + round(8 * $k) - $px}]
    set r [expr {[dict get $i right] + round(8 * $k) - $px}]
    set t [expr {[dict get $i top] + round(8 * $k) - $py}]
    set b [expr {max([dict get $i bottom], [dict get $i keyboard]) + round(12 * $k) - $py}]
    ::place .toyhost_pad -x $l -rely 1.0 -y [expr {-$b}] -anchor sw
    ::place .toyhost_ab -relx 1.0 -x [expr {-$r}] -rely 1.0 -y [expr {-$b}] -anchor se
    ::place .toyhost_start -relx 1.0 -x [expr {-$r}] -y $t -anchor ne
    raise .toyhost_pad
    raise .toyhost_ab
    raise .toyhost_start
}

# Makes the game fill the screen: the largest zoom of the window at which
# the game, at its requested size, fits inside the insets with room for
# the touch buttons on each side, with the game in the middle (the
# padding of `.`). The buttons go in the margins and never cover the
# game.
proc ::toyhost::fit {} {
    variable zoom
    variable fitting 0
    set z $zoom
    set i [tk insets .]
    # The window, the insets, and the game at a zoom of 1.
    set w [expr {[winfo width .] * $z}]
    set h [expr {[winfo height .] * $z}]
    set sx [expr {max([dict get $i left], [dict get $i right]) * $z}]
    set sy [expr {max([dict get $i top], [dict get $i bottom], [dict get $i keyboard]) * $z}]
    set rw [expr {[winfo reqwidth .] - 2 * [. cget -padx]}]
    set rh [expr {[winfo reqheight .] - 2 * [. cget -pady]}]
    if {$rw <= 1 || $rh <= 1 || $w <= 1 || $h <= 1} return
    # The width of the buttons on each side, at a zoom of 1: the d-pad and
    # A and B are 160 pixels and a gap of 8 on each side. A game of
    # toy(direct) has no buttons.
    variable direct
    set bw [expr {$direct ? 0 : 176}]
    set nz [expr {min(($w - 2 * ($sx + $bw)) / double($rw), ($h - 2 * $sy) / double($rh))}]
    set nz [expr {round(max(0.5, min(4.0, $nz)) * 100) / 100.0}]
    # A change below 0.02 is a rounding of the size: no new zoom, so a
    # resize cannot start a loop of fits.
    if {abs($nz - $zoom) >= 0.02} {
        set zoom $nz
        wm attributes . -zoom $zoom
    }
    set lw [expr {$w / $zoom}]
    set lh [expr {$h / $zoom}]
    set px [expr {max(int(($lw - $rw) / 2), int(ceil($sx / $zoom)))}]
    set py [expr {max(int(($lh - $rh) / 2), int(ceil($sy / $zoom)))}]
    if {abs($px - [. cget -padx]) > 1 || abs($py - [. cget -pady]) > 1} {
        . configure -padx $px -pady $py
    }
    if {$direct} {
        after 0 {update idletasks; ::toyhost::report}
        return
    }
    # The buttons keep their size on the screen (1 / the zoom), or shrink
    # to the margin beside the game when the zoom is at its floor of 0.5.
    set margin [expr {[. cget -padx] - ceil($sx / $zoom) - 16}]
    set k [expr {max(min(1.0, $margin * $zoom / 160.0), 0.3) / $zoom}]
    variable built
    if {![info exists built] || abs($built - $k) > 0.01 || ![winfo exists .toyhost_pad]} {
        set built $k
        pad $k
        buttons $k
        lights
    }
    place $k
    after 0 {update idletasks; ::toyhost::report}
}

# One line for a test on a device (tests/android-device.sh): the zoom and
# the box (x y width height) of each touch button, in logical pixels.
proc ::toyhost::report {} {
    variable zoom
    variable direct
    set out "toyhost: zoom $zoom"
    if {$direct} {
        puts "$out direct [winfo width .] [winfo height .] [. cget -padx] [. cget -pady]"
        return
    }
    foreach w {.toyhost_pad .toyhost_ab .toyhost_start} {
        if {![winfo exists $w]} return
        append out " [winfo x $w] [winfo y $w] [winfo width $w] [winfo height $w]"
    }
    puts $out
}

proc ::toyhost::later {} {
    variable fitting
    if {$fitting} return
    set fitting 1
    # Not `after idle`: a game has a timer due at each frame, and idle
    # scripts run only when no other work is due.
    after 0 ::toyhost::fit
}

# The file of the save: toy.save in `tk appdata`, or in the current
# folder when the backend gives no folder.
proc ::toyhost::savefile {} {
    if {[catch {tk appdata} dir]} {set dir ""}
    if {$dir eq ""} {return toy.save}
    return "$dir/toy.save"
}

proc ::toyhost::save {args} {
    if {[info commands ::open] eq "" || ![info exists ::toy(save)]} return
    catch {
        set f [open [savefile] w]
        puts -nonewline $f $::toy(save)
        close $f
    }
}

proc ::toyhost::start {} {
    variable zoom 1.0
    variable fitting 0
    bind all <KeyPress> {+::toyhost::key %K 1}
    bind all <KeyRelease> {+::toyhost::key %K 0}
    # The saved state of the last run.
    if {[info commands ::open] ne "" && [info commands ::toy_restore] ne "" && ![catch {open [::toyhost::savefile]} f]} {
        set data [read $f]
        close $f
        if {$data ne ""} {::toy_restore $data}
    }
    trace add variable ::toy(save) write ::toyhost::save
    variable touch
    variable direct
    if {![info exists touch] && [catch {tk touchscreen} touch]} {set touch 0}
    set direct [expr {[info exists ::toy(direct)] && $::toy(direct) eq "1"}]
    if {!$touch} return
    set orient landscape
    if {$direct} {
        set ::toy(touch) 1
        if {[info exists ::toy(orient)] && $::toy(orient) in {landscape portrait any}} { set orient $::toy(orient) }
    }
    wm attributes . -orientation $orient
    update idletasks
    fit
    bind . <<Insets>> {+::toyhost::later}
    bind . <Configure> {+if {"%W" eq "."} ::toyhost::later}
}

# The game is sourced first, so its toy_input exists here.
if {[info commands ::toy_input] ne ""} ::toyhost::start
