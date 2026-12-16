# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The lamplighter, the hero of docs/toys/lamplighter.tcl and the mascot
# of the film. He is drawn exactly as the game paints him: a cloak, a
# face, a hat, and a flame on a pole, with the same shapes, colors, walk
# bob and flicker, at a scale. Embers rise from his flame, as in the
# game. A glow of six rings, as the lamps of the game have, is drawn
# only on a flat background, which a scene names.
#
#     mascot C TAG ?BG?         makes the items, tagged TAG; with BG,
#                               a flat background color, a glow that
#                               fades into it (::mascotBg(TAG) can change)
#     mascotAt C TAG X Y S ?F? ?WALK? ?HOP?
#                               puts his feet at X,Y at scale S (1 is the
#                               size in the game), facing F (1 right, -1
#                               left); WALK 1 gives the walk bob; HOP
#                               0..1 is the game's squash (sx, sy) down,
#                               then a stretch up that settles
#     mascotFlame C TAG         gives the X Y of the flame now

set ::mascotEmbers 8
proc mascot {c tag {bg ""}} {
    set ::mascotBg($tag) $bg
    if {$bg eq ""} { set bg #000000 }
    unset -nocomplain ::mascotFlame($tag)
    for {set k 6} {$k >= 1} {incr k -1} {
        $c create oval 0 0 1 1 -width 0 -fill $bg -tags [list $tag ${tag}glow ${tag}glow$k] -state [expr {$::mascotBg($tag) eq "" ? "hidden" : "normal"}]
    }
    for {set k 0} {$k < $::mascotEmbers} {incr k} {
        $c create rectangle 0 0 1 1 -width 0 -fill #ffb35c -tags [list $tag ${tag}emb ${tag}emb$k]
    }
    $c create rectangle 0 0 1 1 -width 0 -fill #4a86a8 -tags [list $tag ${tag}cloak]
    $c create rectangle 0 0 1 1 -width 0 -fill #f2d2ac -tags [list $tag ${tag}face]
    $c create rectangle 0 0 1 1 -width 0 -fill #1a1426 -tags [list $tag ${tag}hat]
    $c create line 0 0 1 1 -fill #c8b088 -tags [list $tag ${tag}pole]
    $c create oval 0 0 1 1 -width 0 -fill #ff9a3c -tags [list $tag ${tag}flame]
    $c create oval 0 0 1 1 -width 0 -fill #ffd27a -tags [list $tag ${tag}core]
}

proc mascotAt {c tag x y s {f 1} {walk 1} {hop 0.0}} {
    set ms [clock milliseconds]
    # The game counts frames at 60 a second.
    set fr [expr {$ms / 16.667}]
    # The hop: the game's sx and sy, a squash, then a stretch that settles.
    set sx 1.0; set sy 1.0
    if {$hop > 0 && $hop < 1} {
        if {$hop < 0.35} {
            set q [expr {sin($hop / 0.35 * 3.14159265)}]
            set sy [expr {1 - 0.16 * $q}]; set sx [expr {1 + 0.12 * $q}]
        } else {
            set p [expr {($hop - 0.35) / 0.65}]
            set q [expr {sin($p * 3.14159265) * (1 - $p)}]
            set sy [expr {1 + 0.25 * $q}]; set sx [expr {1 - 0.10 * $q}]
        }
    }
    # The paint code of the game, at scale S.
    set w [expr {6.5 * $sx * $s}]; set hh [expr {19 * $sy * $s}]
    set bob [expr {$walk ? sin($fr * 0.5) * $s : 0}]
    $c coords ${tag}cloak [expr {$x - $w}] [expr {$y - $hh * 0.72}] [expr {$x + $w}] $y
    $c coords ${tag}face [expr {$x - $w * 0.7}] [expr {$y - $hh}] [expr {$x + $w * 0.7}] [expr {$y - $hh * 0.68 + $bob}]
    $c coords ${tag}hat [expr {$x - $w - $s}] [expr {$y - $hh - 2 * $s}] [expr {$x + $w + $s}] [expr {$y - $hh}]
    set px [expr {$x + $f * 7 * $s}]; set py [expr {$y - $hh - 6 * $s}]
    $c coords ${tag}pole [expr {$x + $f * 3 * $s}] [expr {$y - 4 * $s}] $px $py
    $c itemconfigure ${tag}pole -width [expr {max(1.0, 2 * $s)}]
    set fl [expr {(2.4 + sin($fr * 0.4) * 0.8) * $s}]
    $c coords ${tag}flame [expr {$px - $fl - $s}] [expr {$py - $fl - 3 * $s}] [expr {$px + $fl + $s}] [expr {$py + $fl}]
    $c coords ${tag}core [expr {$px - 1.2 * $s}] [expr {$py - 2 * $s}] [expr {$px + 1.2 * $s}] [expr {$py + $s}]
    # The glow: six rings that mix the gold of the flame into the scene,
    # as the lamps of the game do.
    set bg $::mascotBg($tag)
    if {$bg ne ""} { foreach k {6 5 4 3 2 1} a {0.07 0.13 0.2 0.29 0.4 0.56} {
        set r [expr {(3 + $k * 4.5) * $s * (0.97 + 0.03 * sin($fr * 0.4 + $k))}]
        $c coords ${tag}glow$k [expr {$px - $r}] [expr {$py - 2 * $s - $r}] [expr {$px + $r}] [expr {$py - 2 * $s + $r}]
        $c itemconfigure ${tag}glow$k -fill [mix $bg #ffd27a [expr {$a * 0.8}]]
    } }
    # The embers of the game: one each 5 frames, rising for 30 frames
    # with a small drift, #ffb35c, going small as they die.
    set n $::mascotEmbers
    for {set k 0} {$k < $n} {incr k} {
        set ph [expr {$fr / 30.0 + $k / double($n)}]
        set life [expr {$ph - floor($ph)}]
        set seed [expr {floor($ph) * 7.13 + $k * 3.7}]
        set ex [expr {$px + sin($seed) * 0.2 * 30 * $life * $s}]
        set ey [expr {$py - 2 * $s - 0.6 * 30 * $life * $s}]
        set r [expr {0.6 * $s * (1 - $life)}]
        $c coords ${tag}emb$k [expr {$ex - $r}] [expr {$ey - $r}] [expr {$ex + $r}] [expr {$ey + $r}]
        $c itemconfigure ${tag}emb$k -fill [mix #ffd27a #ff9a3c $life]
    }
    set ::mascotFlame($tag) [list $px $py]
}

proc mascotFlame {c tag} { return $::mascotFlame($tag) }
