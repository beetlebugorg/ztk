# The look of a program: its title, its color, a tagline, and an icon.
# The model writes the look in the manifest; the icon is a list of
# shapes on a square of 100 by 100 (circle, rect, line, poly, arc,
# text), with a fill, a stroke, and a width. The Workshop checks each
# shape and draws it, so an icon is data and never code. A program with
# no look gets one from words in its name: a clock for a timer, a sun
# for the weather, and so on, so each program has an icon.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::icon {}

# A color of the form #rrggbb, or the default.
proc ::workshop::icon::Color {c def} {
    expr {[regexp {^#[0-9a-fA-F]{6}$} $c] ? $c : $def}
}

# The look of a manifest: a dict with title, color, tagline, and icon
# (a list of checked shapes). Shapes that are wrong are dropped.
proc ::workshop::icon::look {m} {
    set name [expr {[dict exists $m name] ? [dict get $m name] : "program"}]
    set l [expr {[dict exists $m look] && ![catch {dict size [dict get $m look]}] ? [dict get $m look] : {}}]
    set fb [fallback $name]
    set title [expr {[dict exists $l title] ? [string range [dict get $l title] 0 31] : [Title $name]}]
    set color [Color [expr {[dict exists $l color] ? [dict get $l color] : ""}] [dict get $fb color]]
    set tag [expr {[dict exists $l tagline] ? [string range [dict get $l tagline] 0 79] : ""}]
    set shapes {}
    if {[dict exists $l icon]} {
        foreach s [dict get $l icon] {
            if {[llength $shapes] >= 24} { break }
            if {![catch {Check $s} c]} { lappend shapes $c }
        }
    }
    if {![llength $shapes]} { set shapes [dict get $fb icon] }
    dict create title $title color $color tagline $tag icon $shapes
}

proc ::workshop::icon::Title {name} {
    set out {}
    foreach w [split $name -] { lappend out [string totitle $w] }
    join $out " "
}

# One shape: its kind, its numbers (0 to 100), and its paint.
proc ::workshop::icon::Check {s} {
    dict size $s
    foreach k {circle rect line poly arc text} {
        if {![dict exists $s $k]} { continue }
        set v [dict get $s $k]
        if {$k eq "text"} {
            lassign $v x y t
            set nums [list $x $y]
            set v [list $x $y [string range $t 0 3]]
        } else {
            set nums $v
        }
        foreach n $nums { if {![string is double -strict $n] || $n < -400 || $n > 400} { error number } }
        set paint {}
        foreach p {fill stroke} {
            if {[dict exists $s $p]} { dict set paint $p [Color [dict get $s $p] ""] }
        }
        set w [expr {[dict exists $s width] && [string is double -strict [dict get $s width]] ? min(12.0, max(0.5, [dict get $s width])) : 4}]
        return [list $k $v $paint $w]
    }
    error kind
}

# Draws the icon of LOOK on canvas C in the square X Y of side SIZE, on
# a tile of its color. TAG marks each item.
proc ::workshop::icon::draw {c x y size look tag} {
    set col [dict get $look color]
    Squircle $c $x $y $size [Mix $col #0c0b0a 0.84] [Mix $col #0c0b0a 0.3] $tag
    # The drawing sits in the middle 70 % of the hexagon.
    set x [expr {$x + $size * 0.15}]
    set y [expr {$y + $size * 0.15}]
    set k [expr {$size * 0.7 / 100.0}]
    foreach s [dict get $look icon] {
        lassign $s kind v paint w
        set fill [expr {[dict exists $paint fill] ? [dict get $paint fill] : ""}]
        set stroke [expr {[dict exists $paint stroke] ? [dict get $paint stroke] : ""}]
        if {$fill eq "" && $stroke eq ""} { set stroke $col }
        set lw [expr {max(1.0, $w * $k)}]
        set pts {}
        set i 0
        foreach n $v {
            if {$kind eq "text" && $i == 2} { break }
            lappend pts [expr {($i % 2 ? $y : $x) + $n * $k}]
            incr i
        }
        switch -- $kind {
            circle {
                lassign $v cx cy r
                set cx [expr {$x + $cx * $k}]; set cy [expr {$y + $cy * $k}]; set r [expr {$r * $k}]
                $c create oval [expr {$cx - $r}] [expr {$cy - $r}] [expr {$cx + $r}] [expr {$cy + $r}] \
                    -fill $fill -outline $stroke -width $lw -tags $tag
            }
            rect {
                lassign $v rx ry rw rh
                $c create rectangle [expr {$x + $rx * $k}] [expr {$y + $ry * $k}] \
                    [expr {$x + ($rx + $rw) * $k}] [expr {$y + ($ry + $rh) * $k}] \
                    -fill $fill -outline $stroke -width $lw -tags $tag
            }
            line {
                if {[llength $pts] >= 4} {
                    $c create line {*}$pts -fill [expr {$stroke ne "" ? $stroke : $fill}] -width $lw \
                        -capstyle round -joinstyle round -tags $tag
                }
            }
            poly {
                if {[llength $pts] >= 6} { $c create polygon {*}$pts -fill $fill -outline $stroke -width $lw -tags $tag }
            }
            arc {
                lassign $v cx cy r st ex
                set cx [expr {$x + $cx * $k}]; set cy [expr {$y + $cy * $k}]; set r [expr {$r * $k}]
                $c create arc [expr {$cx - $r}] [expr {$cy - $r}] [expr {$cx + $r}] [expr {$cy + $r}] \
                    -start $st -extent $ex -style arc -outline [expr {$stroke ne "" ? $stroke : $fill}] -width $lw -tags $tag
            }
            text {
                lassign $v tx ty t
                $c create text [expr {$x + $tx * $k}] [expr {$y + $ty * $k}] -text $t \
                    -fill [expr {$fill ne "" ? $fill : $stroke}] -font [list TkDefaultFont [expr {max(8, int(30 * $k))}] bold] -tags $tag
            }
        }
    }
}

# The tile under an icon: a hexagon with flat sides left and right, a
# dark tint of the color, and a rim of the color.
proc ::workshop::icon::Squircle {c x y s fill rim tag} {
    set cx [expr {$x + $s / 2.0}]
    set cy [expr {$y + $s / 2.0}]
    set r [expr {$s * 0.56}]
    set pts {}
    for {set i 0} {$i < 6} {incr i} {
        set a [expr {acos(-1) / 3 * $i + acos(-1) / 6}]
        lappend pts [expr {$cx + $r * cos($a)}] [expr {$cy + $r * sin($a)}]
    }
    $c create polygon {*}$pts -fill $fill -outline $rim -width [expr {max(1.5, $s / 40.0)}] -tags $tag
}

# A mix of two colors: A with the part T of B.
proc ::workshop::icon::Mix {a b t} {
    scan $a #%2x%2x%2x r1 g1 b1
    scan $b #%2x%2x%2x r2 g2 b2
    format #%02x%02x%02x {*}[lmap p [list $r1 $g1 $b1] q [list $r2 $g2 $b2] { expr {int($p + ($q - $p) * $t)} }]
}

# A look from the words of a name, for a program whose manifest has none.
proc ::workshop::icon::fallback {name} {
    set table {
        {timer clock alarm countdown stopwatch} {#ff8a3d {{circle {50 54 32} {} 6} {line {50 54 50 34} {} 6} {line {50 54 64 62} {} 6} {rect {42 12 16 8} {fill #ff8a3d} 1}}}
        {weather sun rain forecast} {#f2c46b {{circle {40 42 16} {fill #f2c46b} 1} {line {40 14 40 20 } {} 5} {line {14 42 20 42} {} 5} {line {21 23 25 27} {} 5} {line {59 23 55 27} {} 5} {poly {38 78 34 66 44 58 56 58 64 50 76 54 80 64 78 78} {fill #e8e4dc} 1}}}
        {game pong play snake tetris ball} {#e86a4a {{rect {14 30 8 40} {fill #e86a4a} 1} {rect {78 30 8 40} {fill #e86a4a} 1} {circle {54 46 7} {fill #f2ede4} 1} {line {50 14 50 86} {stroke #6a4a3a} 3}}}
        {note notes text write journal todo list} {#e8d6a8 {{poly {26 14 64 14 78 28 78 86 26 86} {stroke #e8d6a8} 5} {line {36 40 68 40} {} 5} {line {36 54 68 54} {} 5} {line {36 68 56 68} {} 5}}}
        {music drum synth piano beat sound} {#d97ab0 {{line {38 70 38 24 74 16 74 62} {} 6} {circle {30 70 9} {fill #d97ab0} 1} {circle {66 62 9} {fill #d97ab0} 1}}}
        {draw paint sketch canvas art} {#6ab0d9 {{line {24 76 66 34} {} 10} {poly {66 34 76 24 80 28 70 38} {fill #6ab0d9} 1} {circle {28 74 5} {fill #f2ede4} 1}}}
        {calc calculator math} {#9ad96a {{rect {22 14 56 72} {} 5} {rect {30 22 40 14} {fill #9ad96a} 1} {circle {36 50 4} {fill #9ad96a} 1} {circle {50 50 4} {fill #9ad96a} 1} {circle {64 50 4} {fill #9ad96a} 1} {circle {36 66 4} {fill #9ad96a} 1} {circle {50 66 4} {fill #9ad96a} 1} {circle {64 66 4} {fill #9ad96a} 1}}}
        {photo camera picture image gallery} {#7ad9c4 {{rect {16 30 68 48} {} 5} {circle {50 54 14} {} 5} {rect {36 22 20 8} {fill #7ad9c4} 1}}}
    }
    set words [split [string tolower $name] -]
    foreach {keys look} $table {
        foreach w $words {
            if {$w in $keys} { return [dict create color [lindex $look 0] icon [lindex $look 1]] }
        }
    }
    # A monogram with a ring, in a color of the name.
    set h 7
    foreach ch [split $name ""] { scan $ch %c v; set h [expr {($h * 31 + $v) & 0xffffff}] }
    set col [lindex {#ff8a3d #f2c46b #e86a4a #d97ab0 #6ab0d9 #9ad96a #7ad9c4 #c49af2} [expr {$h % 8}]]
    dict create color $col icon [list [list arc [list 50 50 34 [expr {$h % 360}] 280] {} 6] [list text [list 50 52 [string toupper [string index $name 0]]] [list fill $col] 4]]
}
