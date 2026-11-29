# The native host of the games of the Toys page (docs/toys.md). A game
# reads its input only through `toy_input NAME STATE`: NAME is left,
# right, up, down, a, b, or start, and STATE is press or release. The
# page of the site calls it from the keys, a gamepad, and its touch
# buttons (docs/site/toys.js). In an app, `App.runScript` loads this file
# after the main script when `toy_input` exists, and ::ztk::toy::start:
#
# - binds the keys of the site: the arrows or W, A, S, and D move, Space
#   or Z is A, X is B, and Enter is Start;
# - on a touch screen (`tk touchscreen`), keeps the screen in landscape,
#   makes the game fill the screen (`fit`: the largest `wm attributes
#   -zoom` at which the game fits inside the insets, with the game in the
#   middle), and places a d-pad, A, B, and Start over the window, inside
#   `tk insets`. Each finger gives its own events (<<TouchBegan>>,
#   <<TouchMoved>>, <<TouchEnded>>), so a finger on the d-pad and a tap
#   on A work at the same time. A finger that slides over the d-pad
#   moves its press to the arrow under it;
# - gives the game its saved state with `toy_restore` and stores
#   toy(save) at each change, in the file toy.save of `tk appdata` (the
#   current folder on a desktop), when the app has the file commands.
#
# A press goes to the game when the first holder of a button presses it
# and a release when the last one lets it go, so a key and a finger on
# the same button give one press. toy(sfx) and toy(music) have no sound
# yet.
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::ztk::toy {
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
    variable ink {pad #2a3140 key #3b4456 lit #5d6b85 mark #e8ecf4}
}

proc ::ztk::toy::press {name on} {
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

proc ::ztk::toy::key {sym on} {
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
proc ::ztk::toy::arrow {c x y} {
    set r [expr {[winfo width $c] / 2.0}]
    set dx [expr {$x - $r}]
    set dy [expr {$y - $r}]
    if {hypot($dx, $dy) < $r * 0.2 || hypot($dx, $dy) > $r * 1.2} {return ""}
    if {abs($dx) > abs($dy)} {
        return [expr {$dx < 0 ? "left" : "right"}]
    }
    return [expr {$dy < 0 ? "up" : "down"}]
}

proc ::ztk::toy::finger {id name} {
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
proc ::ztk::toy::lights {} {
    variable finger
    variable ink
    set on {}
    foreach id [array names finger] {lappend on $finger($id)}
    foreach {c names} {.ztk_toy_pad {left right up down} .ztk_toy_ab {a b} .ztk_toy_start {start}} {
        if {![winfo exists $c]} continue
        foreach n $names {
            $c itemconfigure $n -fill [expr {$n in $on ? [dict get $ink lit] : [dict get $ink key]}]
        }
    }
}


# The touch buttons, at the factor k of their size: 1 / the zoom of the
# window, so that they keep their size on the screen.
proc ::ztk::toy::pad {k} {
    variable ink
    set c .ztk_toy_pad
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
    bind $c <<TouchBegan>> {::ztk::toy::finger %d [::ztk::toy::arrow %W %x %y]}
    bind $c <<TouchMoved>> {::ztk::toy::finger %d [::ztk::toy::arrow %W %x %y]}
    bind $c <<TouchEnded>> {::ztk::toy::finger %d ""}
}

proc ::ztk::toy::buttons {k} {
    variable ink
    set c .ztk_toy_ab
    destroy $c
    canvas $c -width [expr {round(160 * $k)}] -height [expr {round(110 * $k)}] -highlightthickness 0 -background [dict get $ink pad]
    $c create oval 86 6 154 74 -fill [dict get $ink key] -outline "" -tags a
    $c create oval 8 36 76 104 -fill [dict get $ink key] -outline "" -tags b
    set big [list -size [expr {max(6, round(18 * $k))}] -weight bold]
    $c create text 120 40 -text A -fill [dict get $ink mark] -font $big
    $c create text 42 70 -text B -fill [dict get $ink mark] -font $big
    $c scale all 0 0 $k $k
    # A is the right half of the canvas, B the left half.
    bind $c <<TouchBegan>> {::ztk::toy::finger %d [expr {%x > [winfo width %W] / 2 ? "a" : "b"}]}
    bind $c <<TouchEnded>> {::ztk::toy::finger %d ""}
    set s .ztk_toy_start
    destroy $s
    canvas $s -width [expr {round(72 * $k)}] -height [expr {round(32 * $k)}] -highlightthickness 0 -background [dict get $ink pad]
    $s create rectangle 2 2 70 30 -fill [dict get $ink key] -outline "" -tags start
    $s create text 36 16 -text Start -fill [dict get $ink mark] -font [list -size [expr {max(5, round(11 * $k))}]]
    $s scale all 0 0 $k $k
    bind $s <<TouchBegan>> {::ztk::toy::finger %d start}
    bind $s <<TouchEnded>> {::ztk::toy::finger %d ""}
}

# Places the touch buttons in the margins beside the game, inside the
# insets. `place` counts from inside the padding of `.`: the
# margin, so the buttons move back by the padding.
proc ::ztk::toy::place {k} {
    set i [tk insets .]
    set px [. cget -padx]
    set py [. cget -pady]
    set l [expr {[dict get $i left] + round(8 * $k) - $px}]
    set r [expr {[dict get $i right] + round(8 * $k) - $px}]
    set t [expr {[dict get $i top] + round(8 * $k) - $py}]
    set b [expr {max([dict get $i bottom], [dict get $i keyboard]) + round(12 * $k) - $py}]
    ::place .ztk_toy_pad -x $l -rely 1.0 -y [expr {-$b}] -anchor sw
    ::place .ztk_toy_ab -relx 1.0 -x [expr {-$r}] -rely 1.0 -y [expr {-$b}] -anchor se
    ::place .ztk_toy_start -relx 1.0 -x [expr {-$r}] -y $t -anchor ne
    raise .ztk_toy_pad
    raise .ztk_toy_ab
    raise .ztk_toy_start
}

# Makes the game fill the screen: the largest zoom of the window at which
# the game, at its requested size, fits inside the insets, with the game
# in the middle (the padding of `.`). The touch buttons go in the margin.
proc ::ztk::toy::fit {} {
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
    set nz [expr {min(($w - 2 * $sx) / double($rw), ($h - 2 * $sy) / double($rh))}]
    set nz [expr {round(max(0.5, min(4.0, $nz)) * 100) / 100.0}]
    if {abs($nz - $zoom) >= 0.01} {
        set zoom $nz
        wm attributes . -zoom $zoom
    }
    set lw [expr {$w / $zoom}]
    set lh [expr {$h / $zoom}]
    . configure -padx [expr {max(int(($lw - $rw) / 2), int(ceil($sx / $zoom)))}] \
        -pady [expr {max(int(($lh - $rh) / 2), int(ceil($sy / $zoom)))}]
    # The buttons keep their size on the screen (1 / the zoom), or shrink
    # to fit the margin beside the game, down to 60 percent of it. With
    # no room, they go over the game.
    set margin [expr {[. cget -padx] - ceil($sx / $zoom) - 8}]
    set k [expr {max(min(1.0, $margin / 160.0), 0.6) / $zoom}]
    pad $k
    buttons $k
    place $k
    lights
}

proc ::ztk::toy::later {} {
    variable fitting
    if {$fitting} return
    set fitting 1
    # Not `after idle`: a game has a timer due at each frame, and idle
    # scripts run only when no other work is due.
    after 0 ::ztk::toy::fit
}

# The file of the save: toy.save in `tk appdata`, or in the current
# folder when the backend gives no folder.
proc ::ztk::toy::savefile {} {
    set dir [tk appdata]
    if {$dir eq ""} {return toy.save}
    return "$dir/toy.save"
}

proc ::ztk::toy::save {args} {
    if {[info commands ::open] eq "" || ![info exists ::toy(save)]} return
    catch {
        set f [open [savefile] w]
        puts -nonewline $f $::toy(save)
        close $f
    }
}


proc ::ztk::toy::start {} {
    variable zoom 1.0
    variable fitting 0
    bind all <KeyPress> {+::ztk::toy::key %K 1}
    bind all <KeyRelease> {+::ztk::toy::key %K 0}
    # The saved state of the last run.
    if {[info commands ::open] ne "" && [info commands ::toy_restore] ne "" && ![catch {open [::ztk::toy::savefile]} f]} {
        set data [read $f]
        close $f
        if {$data ne ""} {::toy_restore $data}
    }
    trace add variable ::toy(save) write ::ztk::toy::save
    if {![tk touchscreen]} return
    wm attributes . -orientation landscape
    update idletasks
    fit
    bind . <<Insets>> {+::ztk::toy::later}
    bind . <Configure> {+if {"%W" eq "."} ::ztk::toy::later}
}
