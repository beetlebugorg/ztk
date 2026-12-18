# Bit, the presence of the Workshop: a cloud of smoke on a canvas that
# floats, forms into a wave while it talks, and relaxes again. It moves
# as a person does who talks to you: a slow sway, a shift of weight,
# and a wave that rises with the words and settles in the pauses.
#
# The cloud is a set of motes. Each mote has a target that the mood
# gives, and each frame moves it by a part of the gap to its target, so
# the cloud flows from one shape to the next:
#
#   idle       a loose cloud; each mote circles its place on its own
#              slow orbit, and the cloud sways and shifts a little
#   listening  the cloud gathers into a calm line with a small ripple
#   thinking   the cloud turns in a tight swirl
#   talking    the motes spread into a wave that travels; its height
#              follows the flow of the text, and falls when it stops
#   happy      the cloud blooms out and rises a little, then settles
#   oops       the cloud sinks and grows dim, then settles
#
# A mote is a soft puff: a photo of 64 by 64 pixels, white in its middle
# and clear at its edge, that the script makes once for the tint of each
# mood as a PNG. Each frame draws the puffs with `ztk::draw image`, each
# at its size and opacity, into a picture at half the size of the
# canvas; `ztk::draw render` makes a photo of it, and a picture item
# shows that photo at the full size. Smoke has no sharp edge, so the
# half size does not show, and it fills a quarter of the pixels. When
# the mood changes, the puffs of the old tint fade out under the new.
#
# Synapses fire inside the smoke: a thin line of light between two
# motes that fades in a third of a second, with a spark at its end.
# Most firings go on from that end to the nearest mote, so a chain
# runs through the cloud. They fire now and then at rest, more while
# it talks, and in bursts while it thinks. The frames run only while
# the canvas is on the screen.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::face {
    variable c ""
    variable mood idle
    variable bg #14171a
    variable smoke #d4dbe3
    # The tint of the smoke in each mood.
    variable tint {
        idle #d4dbe3 listening #9fe7df talking #e6ebf0 thinking #c4b5fd
        happy #a7f3c0 oops #fcd29a
    }
    variable n 44
    variable motes {}
    # The center of the cloud, and where it drifts to.
    variable cx 0.5
    variable cy 0.5
    variable drift {0.5 0.5}
    variable drift_at 0
    # The height of the wave, which rises with each chunk of text.
    variable energy 0.0
    variable mood_since 0
    variable timer ""
    variable shown 1.0
    # The firings: the two motes, the start in ms, and the life in ms.
    variable sparks {}
    variable pool 14
    # The place of each mote on the canvas in the last frame.
    variable pos {}
    # The paint that the puffs have now: they change it only with the
    # mood, and each frame sets only their place and opacity.
    variable from idle
    variable mix 1.0
    # Until when the cloud leans toward the person who types.
    variable attend_until 0
    # At rest it glances aside now and then, as at a passing thought, and
    # a few synapses fire: the start, the side, and the firings to add.
    variable glance_at 0
    variable glance_side 1
    variable idea 0
}

proc ::workshop::face::create {w {bg #14171a}} {
    variable c $w
    variable n
    variable motes {}
    set ::workshop::face::bg $bg
    canvas $w -background $bg -highlightthickness 0 -width 200 -height 140
    for {set i 0} {$i < $n} {incr i} {
        # x y, the phase and speed of its orbit, its radius, and its size.
        lappend motes [list 0.5 0.5 [expr {rand() * 6.283}] [expr {0.4 + rand() * 0.9}] \
            [expr {0.03 + pow(rand(), 1.6) * 0.34}] [expr {pow(rand(), 2.2) * 1.6 + 0.2}] [expr {$i / double($n)}]]
    }
    ztk::draw create ::workshop::face::small
    ztk::draw create ::workshop::face::full
    image create photo ::workshop::face::half
    $w create picture 0 0 -picture ::workshop::face::full -tags smoke
    variable pool
    for {set i 0} {$i < $pool} {incr i} {
        $w create line 0 0 0 0 -tags [list syn s$i] -width 1.5 -capstyle round -state hidden
        $w create oval 0 0 0 0 -tags [list syn k$i] -outline "" -state hidden
    }
    $w paint create spark -type radial -center {0.5 0.5} -radius 0.5 -units item \
        -stops {0 #ffffffff 0.25 #bfe8ffc0 1 #7fc8ff00}
    bind $w <Map> ::workshop::face::Tick
    return $w
}

# The person types: the cloud leans toward the entry for a moment.
proc ::workshop::face::attend {} {
    variable attend_until [expr {[clock milliseconds] + 1200}]
}

# The photo of a puff in the tint of a mood, made at its first use.
proc ::workshop::face::Sprite {m} {
    variable tint
    set img ::workshop::face::puff-$m
    if {[info commands $img] ne ""} { return $img }
    scan [dict get $tint $m] #%2x%2x%2x r g b
    set n 64
    set c [expr {($n - 1) / 2.0}]
    set raw ""
    for {set y 0} {$y < $n} {incr y} {
        append raw \x00
        for {set x 0} {$x < $n} {incr x} {
            set d [expr {hypot($x - $c, $y - $c) / $c}]
            set a [expr {$d >= 1 ? 0 : int(255 * pow(1 - $d * $d, 2.0))}]
            append raw [binary format cccc $r $g $b $a]
        }
    }
    set png "\x89PNG\r\n\x1a\n"
    append png [Chunk IHDR [binary format IIccccc $n $n 8 6 0 0 0]]
    append png [Chunk IDAT [zlib compress $raw]]
    append png [Chunk IEND ""]
    image create photo $img -data $png -format png
    return $img
}

proc ::workshop::face::Chunk {type data} {
    binary format Ia*a*I [string length $data] $type $data [zlib crc32 $type$data]
}

proc ::workshop::face::mood {m} {
    variable mood
    variable from
    variable mix
    if {$m ne $mood} {
        set from $mood
        set mix 0.0
    }
    set mood $m
    variable mood_since [clock milliseconds]
}

# A chunk of the answer arrived: the wave grows.
proc ::workshop::face::talk {} {
    variable energy
    set energy [expr {min(1.0, $energy + 0.25)}]
}

proc ::workshop::face::Mix {a b f} {
    scan $a #%2x%2x%2x r1 g1 b1
    scan $b #%2x%2x%2x r2 g2 b2
    set f [expr {max(0.0, min(1.0, $f))}]
    format #%02x%02x%02x [expr {round($r1 + ($r2 - $r1) * $f)}] \
        [expr {round($g1 + ($g2 - $g1) * $f)}] [expr {round($b1 + ($b2 - $b1) * $f)}]
}

proc ::workshop::face::Tick {} {
    variable c
    variable timer
    after cancel $timer
    if {$c eq "" || ![winfo exists $c] || ![winfo ismapped $c]} { return }
    Frame
    set timer [after 40 ::workshop::face::Tick]
}

proc ::workshop::face::Frame {} {
    variable pos
    variable c
    variable motes
    variable mood
    variable mood_since
    variable energy
    variable cx
    variable cy
    variable drift
    variable drift_at
    variable tint
    variable bg
    variable shown
    set now [clock milliseconds]
    set t [expr {$now / 1000.0}]
    if {$mood in {happy oops} && $now - $mood_since > 3500} { set mood idle }
    set energy [expr {$energy * 0.95}]
    set m $mood
    if {$m in {idle listening} && $energy > 0.08} { set m talking }

    # The center drifts to a new place every few seconds, and comes to
    # the middle to talk.
    if {$now >= $drift_at} {
        set drift_at [expr {$now + 5000 + int(rand() * 5000)}]
        set drift [list [expr {0.42 + rand() * 0.16}] [expr {0.46 + rand() * 0.08}]]
    }
    lassign [expr {$m in {talking listening thinking} ? {0.5 0.5} : $drift}] dx dy
    if {$m eq "happy"} { set dy 0.42 }
    if {$m eq "oops"} { set dy 0.68 }
    set cx [expr {$cx + ($dx - $cx) * 0.015}]
    set cy [expr {$cy + ($dy - $cy) * 0.015}]
    # The sway of a body at rest, and a small nod while it talks.
    set sx [expr {0.018 * sin($t * 0.5) + 0.008 * sin($t * 1.3)}]
    set sy [expr {0.012 * sin($t * 0.8) + ($m eq "talking" ? 0.01 * sin($t * 4.0) * $energy : 0)}]
    # A breath of about 4.5 s: the cloud swells and settles.
    set breath [expr {1.0 + 0.05 * sin($t * 1.4)}]
    # It leans down toward the entry while the person types.
    variable attend_until
    if {$now < $attend_until && $m in {idle listening}} { set sy [expr {$sy + 0.06}] }
    # The glance: a quick turn to one side and back in 0.9 s, every 8
    # to 16 s at rest.
    variable glance_at
    variable glance_side
    variable idea
    if {$glance_at == 0} { set glance_at [expr {$now + 6000}] }
    set gp [expr {($now - $glance_at) / 900.0}]
    if {$gp >= 1.0} {
        set glance_at [expr {$now + 8000 + int(rand() * 8000)}]
        set glance_side [expr {rand() < 0.5 ? -1 : 1}]
    } elseif {$gp >= 0.0 && $m eq "idle"} {
        if {$idea == 0 && $gp > 0.3} { set idea 3 }
        set sx [expr {$sx + 0.035 * $glance_side * sin($gp * 3.1416)}]
        set sy [expr {$sy - 0.015 * sin($gp * 3.1416)}]
    } elseif {$gp < 0.0} {
        set idea 0
    }

    set w [winfo width $c]
    set h [winfo height $c]
    set u [expr {min($w, $h * 1.6) * 0.8}]
    set amp [expr {0.04 + 0.15 * $energy}]
    set target [expr {$m eq "oops" ? 0.55 : 1.0}]
    set shown [expr {$shown + ($target - $shown) * 0.05}]
    variable from
    variable mix
    set mix [expr {min(1.0, $mix + 0.06)}]
    set new [Sprite $m]
    set old [Sprite $from]
    ztk::draw clear ::workshop::face::small
    set out {}
    set pos {}
    set i 0
    foreach mote $motes {
        lassign $mote x y ph sp r sz k
        switch -- $m {
            talking {
                # A wave across the cloud: the place along it is k.
                set wx [expr {0.5 + ($k - 0.5) * 0.9}]
                set env [expr {sin($k * 3.1416)}]
                set tx $wx
                # Two waves of other lengths and speeds, so the shape
                # never repeats, as a voice does not.
                # The band has a body: each mote keeps a place above or
                # below the line, wide in the middle and thin at the ends.
                set band [expr {(0.025 + 0.025 * $energy) * $env * sin($ph * 3.0 + $t * 1.5)}]
                set ty [expr {0.5 + $band + $amp * $env * (0.7 * sin($k * 8.0 - $t * 4.3) + 0.3 * sin($k * 17.0 - $t * 6.1 + 1.3)) + 0.015 * sin($ph + $t * 2)}]
                set ease 0.12
            }
            listening {
                set tx [expr {0.5 + ($k - 0.5) * 0.7}]
                set ty [expr {0.5 + 0.03 * sin($k * 9.0 - $t * 2.0)}]
                set ease 0.1
            }
            thinking {
                set a [expr {$ph + $t * (1.6 + $sp)}]
                set rr [expr {0.06 + $r * 0.7}]
                set tx [expr {0.5 + $rr * cos($a)}]
                set ty [expr {0.5 + $rr * 0.7 * sin($a)}]
                set ease 0.12
            }
            happy {
                set a [expr {$ph + $t * 0.4 * $sp}]
                set rr [expr {$r * 1.25}]
                set tx [expr {$cx + $rr * cos($a)}]
                set ty [expr {$cy + $rr * 0.7 * sin($a)}]
                set ease 0.08
            }
            default {
                # A loose cloud: each mote on its own slow orbit.
                set a [expr {$ph + $t * 0.35 * $sp}]
                set rr [expr {$r * (1.0 + 0.25 * sin($t * 0.7 + $ph))}]
                set tx [expr {$cx + $rr * cos($a)}]
                set ty [expr {$cy + $rr * 0.65 * sin($a * 1.3)}]
                if {$m eq "oops"} { set ty [expr {$ty + 0.04 * $k}] }
                set ease 0.04
            }
        }
        # A slow turbulence that pulls wisps out of the cloud: a sum of
        # waves across space and time, stronger at the edge.
        set tb [expr {$m eq "talking" ? 0.012 : 0.03 + 0.05 * $r}]
        if {$m in {idle oops happy}} {
            set tx [expr {$cx + ($tx - $cx) * $breath}]
            set ty [expr {$cy + ($ty - $cy) * $breath}]
        }
        set tx [expr {$tx + $sx + $tb * sin($ty * 9.0 + $t * 0.9 + $ph) + 0.5 * $tb * sin($ty * 23.0 - $t * 1.7)}]
        set ty [expr {$ty + $sy + $tb * 0.7 * cos($tx * 11.0 - $t * 1.1 + $ph)}]
        # The motes at the edge follow late, so each move of the cloud
        # draws a trail of smoke behind it. The wave needs each mote
        # on its place, so it has no trail.
        if {$m ne "talking"} { set ease [expr {$ease / (1.0 + 2.5 * $r)}] }
        set x [expr {$x + ($tx - $x) * $ease}]
        set y [expr {$y + ($ty - $y) * $ease}]
        lappend out [list $x $y $ph $sp $r $sz $k]
        set px [expr {($w - $u) / 2.0 + $x * $u}]
        set py [expr {$h / 2.0 + ($y - 0.5) * $u / 1.6}]
        lappend pos $px $py
        # A puff is wider than high, more so in the wave, and it
        # breathes a little as smoke does.
        set fl [expr {0.75 + 0.25 * sin($t * 1.7 * $sp + $ph)}]
        # Small puffs are dense, large ones faint.
        set rx [expr {$u * (0.025 + 0.1 * $sz * $sz) * ($m eq "talking" ? 0.9 : 1.0) * (0.9 + 0.15 * $fl)}]
        set op [expr {min(1.0, 0.14 + 0.45 / (1.0 + 2.5 * $sz)) * $fl * $shown * ($m eq "thinking" ? 0.7 : 1.0)}]
        set ry [expr {$rx * ($m in {talking listening} ? 0.7 : 0.8)}]
        set dx [expr {($px - $rx) / 2.0}]
        set dy [expr {($py - $ry) / 2.0}]
        if {$mix < 1.0} {
            ztk::draw image ::workshop::face::small $old $dx $dy $rx $ry -opacity [expr {$op * (1.0 - $mix)}]
        }
        ztk::draw image ::workshop::face::small $new $dx $dy $rx $ry -opacity [expr {$op * $mix}]
        incr i
    }
    set motes $out
    set hw [expr {max(1, $w / 2)}]
    set hh [expr {max(1, $h / 2)}]
    ztk::draw render ::workshop::face::small ::workshop::face::half $hw $hh
    ztk::draw clear ::workshop::face::full
    ztk::draw image ::workshop::face::full ::workshop::face::half 0 0 $w $h
    Fire $m $now $u
}

# Starts, chains, and draws the firings of the synapses.
proc ::workshop::face::Fire {m now u} {
    variable c
    variable sparks
    variable pool
    variable pos
    variable shown
    set n [expr {[llength $pos] / 2}]
    if {$n < 2} { return }
    set rate [dict get {idle 0.04 listening 0.08 talking 0.25 thinking 0.6 happy 0.35 oops 0.01} $m]
    variable idea
    if {$idea > 0 && [llength $sparks] < $pool} {
        set a [expr {int(rand() * $n)}]
        lappend sparks [list $a [Near $a $u] $now [expr {220 + int(rand() * 180)}]]
        set idea [expr {$idea == 1 ? -1 : $idea - 1}]
    }
    if {[llength $sparks] < $pool && rand() < $rate} {
        set a [expr {int(rand() * $n)}]
        lappend sparks [list $a [Near $a $u] $now [expr {180 + int(rand() * 220)}]]
    }
    set keep {}
    foreach sp $sparks {
        lassign $sp a b born life
        if {$now - $born < $life} { lappend keep $sp; continue }
        # A firing goes on from its end, now and then.
        if {rand() < 0.55 && [llength $keep] < $pool} {
            lappend keep [list $b [Near $b $u $a] $now [expr {150 + int(rand() * 200)}]]
        }
    }
    set sparks $keep
    for {set i 0} {$i < $pool} {incr i} {
        if {$i >= [llength $sparks]} {
            $c itemconfigure s$i -state hidden
            $c itemconfigure k$i -state hidden
            continue
        }
        lassign [lindex $sparks $i] a b born life
        set f [expr {($now - $born) / double($life)}]
        # The line runs out from a to b in the first part of its life,
        # then fades.
        set grow [expr {min(1.0, $f * 2.5)}]
        set fade [expr {(1.0 - $f) * $shown}]
        lassign [lrange $pos [expr {$a * 2}] [expr {$a * 2 + 1}]] x1 y1
        lassign [lrange $pos [expr {$b * 2}] [expr {$b * 2 + 1}]] x2 y2
        set xe [expr {$x1 + ($x2 - $x1) * $grow}]
        set ye [expr {$y1 + ($y2 - $y1) * $grow}]
        $c coords s$i $x1 $y1 $xe $ye
        $c itemconfigure s$i -state normal -fill [format #cfeeff%02x [expr {int(200 * $fade)}]]
        set kr [expr {$u * (0.008 + 0.02 * $fade)}]
        $c coords k$i [expr {$xe - $kr}] [expr {$ye - $kr}] [expr {$xe + $kr}] [expr {$ye + $kr}]
        $c itemconfigure k$i -state normal -fills [list [dict create paint spark opacity $fade blend screen]]
    }
    $c raise syn
}

# The mote nearest to mote a, other than a and not.
proc ::workshop::face::Near {a u {not -1}} {
    variable pos
    lassign [lrange $pos [expr {$a * 2}] [expr {$a * 2 + 1}]] x y
    set best -1
    set bd 1e9
    set n [expr {[llength $pos] / 2}]
    # A few motes at random: the nearest of them, so the chains wander.
    for {set j 0} {$j < 8} {incr j} {
        set i [expr {int(rand() * $n)}]
        if {$i == $a || $i == $not} { continue }
        lassign [lrange $pos [expr {$i * 2}] [expr {$i * 2 + 1}]] x2 y2
        set d [expr {hypot($x2 - $x, $y2 - $y)}]
        if {$d < $bd && $d > $u * 0.02} { set bd $d; set best $i }
    }
    return [expr {$best < 0 ? ($a + 1) % $n : $best}]
}
