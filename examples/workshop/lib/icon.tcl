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
    set kinds {orbit rise fall drift pulse bounce twinkle swirl breathe}
    set smoke [expr {[dict exists $l smoke] && [dict get $l smoke] in $kinds ? [dict get $l smoke] : [dict get $fb smoke]}]
    dict create title $title color $color tagline $tag icon $shapes smoke $smoke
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
    # The drawn art of the program (art.tcl), from its title.
    variable style
    if {![info exists style] || $style eq "art"} {
        set kind [expr {[dict exists $look art] ? [dict get $look art] : [::workshop::art::kind [dict get $look title]]}]
        set img [::workshop::art::image $kind $size $col]
        $c create image [expr {$x + $size / 2.0}] [expr {$y + $size / 2.0}] -image $img -tags $tag
        return
    }
    Squircle $c $x $y $size [Mix $col #0c0b0a 0.84] [Mix $col #0c0b0a 0.3] $tag
    # The drawing sits in the middle 70 % of the hexagon.
    set x [expr {$x + $size * 0.1}]
    set y [expr {$y + $size * 0.1}]
    set k [expr {$size * 0.8 / 100.0}]
    variable style
    if {![info exists style]} { set style line }
    # Made of smoke: the smoke draws the shape (Frame), no solid shape.
    if {$style eq "smoke"} { return }
    # Bold: thick strokes, filled shapes, and a shadow of a dark tone
    # under them.
    if {$style eq "bold"} {
        set dark [Mix $col #0c0b0a 0.55]
        set saved [dict get $look icon]
        set big {}
        foreach s $saved {
            lassign $s kind v paint w
            set f [expr {[dict exists $paint fill] ? [dict get $paint fill] : ""}]
            set st [expr {[dict exists $paint stroke] ? [dict get $paint stroke] : $col}]
            if {$kind in {poly circle rect} && $f eq ""} { dict set paint fill [Mix $st #0c0b0a 0.6] }
            lappend big [list $kind $v $paint [expr {$w * 1.8}]]
        }
        set shadow [lmap s $big { lassign $s kind v paint w; list $kind $v [dict create fill $dark stroke $dark] $w }]
        set style line
        draw $c [expr {$x - $size * 0.1 + $size * 0.035}] [expr {$y - $size * 0.1 + $size * 0.045}] $size [dict replace $look icon $shadow] $tag
        draw $c [expr {$x - $size * 0.1}] [expr {$y - $size * 0.1}] $size [dict replace $look icon $big] $tag
        set style bold
        return
    }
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
                if {[llength $pts] >= 6} { $c create polygon {*}$pts -fill $fill -outline $stroke -width $lw -joinstyle round -tags $tag }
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

# Points along the shapes of an icon, on the square of 100: the puffs of
# the smoke style sit on them, so the smoke takes the shape.
proc ::workshop::icon::points {look} {
    set out {}
    foreach s [dict get $look icon] {
        lassign $s kind v
        switch -- $kind {
            circle {
                lassign $v cx cy r
                set n [expr {max(6, int($r / 3))}]
                for {set i 0} {$i < $n} {incr i} {
                    set a [expr {6.2832 * $i / $n}]
                    lappend out [expr {$cx + $r * cos($a)}] [expr {$cy + $r * sin($a)}]
                }
            }
            rect {
                lassign $v x y w h
                foreach {a b c d} [list $x $y [expr {$x + $w}] $y [expr {$x + $w}] $y [expr {$x + $w}] [expr {$y + $h}] [expr {$x + $w}] [expr {$y + $h}] $x [expr {$y + $h}] $x [expr {$y + $h}] $x $y] {
                    for {set t 0} {$t < 1} {set t [expr {$t + 0.25}]} { lappend out [expr {$a + ($c - $a) * $t}] [expr {$b + ($d - $b) * $t}] }
                }
            }
            line - poly {
                set pts $v
                if {$kind eq "poly"} { lappend pts {*}[lrange $v 0 1] }
                foreach {a b} [lrange $pts 0 end-2] {c d} [lrange $pts 2 end] {
                    if {$c eq ""} break
                    set n [expr {max(1, int(hypot($c - $a, $d - $b) / 6))}]
                    for {set i 0} {$i < $n} {incr i} { lappend out [expr {$a + ($c - $a) * $i / double($n)}] [expr {$b + ($d - $b) * $i / double($n)}] }
                }
            }
            arc {
                lassign $v cx cy r st ex
                for {set i 0} {$i <= 10} {incr i} {
                    set a [expr {-($st + $ex * $i / 10.0) * 3.14159 / 180}]
                    lappend out [expr {$cx + $r * cos($a)}] [expr {$cy + $r * sin($a)}]
                }
            }
            text { lappend out {*}[lrange $v 0 1] }
        }
    }
    return [lrange $out 0 159]
}

# The tile under an icon: a hexagon with flat sides left and right, a
# dark tint of the color, and a rim of the color.
proc ::workshop::icon::Squircle {c x y s fill rim tag} {
    variable shape
    if {![info exists shape]} { set shape none }
    set cx [expr {$x + $s / 2.0}]
    set cy [expr {$y + $s / 2.0}]
    set lw [expr {max(1.5, $s / 40.0)}]
    switch -- $shape {
        none {}
        circle {
            set r [expr {$s * 0.53}]
            $c create oval [expr {$cx - $r}] [expr {$cy - $r}] [expr {$cx + $r}] [expr {$cy + $r}] -fill $fill -outline $rim -width $lw -tags $tag
        }
        glow {
            # No frame: a soft glow of the color behind the drawing.
            for {set i 6} {$i >= 1} {incr i -1} {
                set r [expr {$s * (0.18 + 0.06 * $i)}]
                $c create oval [expr {$cx - $r}] [expr {$cy - $r}] [expr {$cx + $r}] [expr {$cy + $r}] \
                    -fill [Mix $rim #0c0b0a [expr {0.55 + 0.07 * $i}]] -outline "" -tags $tag
            }
        }
        diamond {
            set r [expr {$s * 0.6}]
            $c create polygon $cx [expr {$cy - $r}] [expr {$cx + $r}] $cy $cx [expr {$cy + $r}] [expr {$cx - $r}] $cy -fill $fill -outline $rim -width $lw -tags $tag
        }
        octagon {
            set r [expr {$s * 0.55}]
            set pts {}
            for {set i 0} {$i < 8} {incr i} {
                set a [expr {acos(-1) / 4 * $i + acos(-1) / 8}]
                lappend pts [expr {$cx + $r * cos($a)}] [expr {$cy + $r * sin($a)}]
            }
            $c create polygon {*}$pts -fill $fill -outline $rim -width $lw -tags $tag
        }
        softhex - softoct - softtri {
            # A polygon with round corners: each corner is cut at a part
            # of its sides, and the curve passes the corner.
            set k [dict get {softhex 6 softoct 8 softtri 3} $shape]
            set r [expr {$s * [dict get {softhex 0.58 softoct 0.56 softtri 0.72} $shape]}]
            set off [dict get {softhex 0.5 softoct 0.125 softtri -0.5} $shape]
            set cy2 [expr {$shape eq "softtri" ? $cy + $s * 0.1 : $cy}]
            set corners {}
            for {set i 0} {$i < $k} {incr i} {
                set a [expr {2 * acos(-1) / $k * ($i + $off)}]
                lappend corners [list [expr {$cx + $r * cos($a)}] [expr {$cy2 + $r * sin($a)}]]
            }
            set pts {}
            set t 0.34
            for {set i 0} {$i < $k} {incr i} {
                lassign [lindex $corners [expr {($i + $k - 1) % $k}]] px py
                lassign [lindex $corners $i] qx qy
                lassign [lindex $corners [expr {($i + 1) % $k}]] nx ny
                lappend pts [expr {$qx + ($px - $qx) * $t}] [expr {$qy + ($py - $qy) * $t}] $qx $qy \
                    [expr {$qx + ($nx - $qx) * $t}] [expr {$qy + ($ny - $qy) * $t}]
            }
            $c create polygon {*}$pts -smooth 1 -fill $fill -outline $rim -width $lw -tags $tag
        }
        default {
            set r [expr {$s * 0.56}]
            set pts {}
            for {set i 0} {$i < 6} {incr i} {
                set a [expr {acos(-1) / 3 * $i + acos(-1) / 6}]
                lappend pts [expr {$cx + $r * cos($a)}] [expr {$cy + $r * sin($a)}]
            }
            $c create polygon {*}$pts -fill $fill -outline $rim -width $lw -tags $tag
        }
    }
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
    # The smoke of each kind of program moves as its thing does.
    set moves {
        {timer clock alarm countdown stopwatch hourglass egg} fall
        {weather sun rain forecast cloud wind} drift
        {game pong play snake tetris ball} bounce
        {music drum synth piano beat sound} pulse
        {star stars sky night space} twinkle
        {plant water garden tea coffee cook kitchen} rise
        {note notes text write journal todo list} drift
        {draw paint sketch canvas art} swirl
    }
    set words [split [string tolower $name] -]
    set smoke ""
    foreach {keys mv} $moves {
        foreach w $words { if {$smoke eq "" && $w in $keys} { set smoke $mv } }
    }
    foreach {keys look} $table {
        foreach w $words {
            if {$w in $keys} { return [dict create color [lindex $look 0] icon [lindex $look 1] smoke [expr {$smoke eq "" ? "orbit" : $smoke}]] }
        }
    }
    # A monogram with a ring, in a color of the name.
    set h 7
    foreach ch [split $name ""] { scan $ch %c v; set h [expr {($h * 31 + $v) & 0xffffff}] }
    set col [lindex {#ff8a3d #f2c46b #e86a4a #d97ab0 #6ab0d9 #9ad96a #7ad9c4 #c49af2} [expr {$h % 8}]]
    dict create smoke [expr {$smoke eq "" ? [lindex {orbit breathe swirl} [expr {$h % 3}]] : $smoke}] color $col icon [list [list arc [list 50 50 34 [expr {$h % 360}] 280] {} 6] [list text [list 50 52 [string toupper [string index $name 0]]] [list fill $col] 4]]
}

# The living icons: behind each drawing, a small cloud of puffs of
# smoke in the color of the program, as Bit is made. The way it moves
# comes from a hash of the name, so each program has its own: it
# orbits, rises as from a cup, breathes in and out, or swirls, at its
# own slow pace. All clouds draw into one picture at half size, about 8
# times a second, and only while the home screen shows.
namespace eval ::workshop::icon { variable clouds {}; variable after ""; variable hand {-1 -1 0} }

# The mouse, or a finger that drags on no icon: the smoke near it wisps
# toward it, and settles back in two seconds when it goes.
proc ::workshop::icon::hand {x y} {
    variable hand [list $x $y [clock milliseconds]]
}

proc ::workshop::icon::Puff {col} {
    set img ::workshop::icon::puff-[string range $col 1 end]
    if {[info commands $img] ne ""} { return $img }
    scan $col #%2x%2x%2x r g b
    set n 48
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
    append png [::workshop::face::Chunk IHDR [binary format IIccccc $n $n 8 6 0 0 0]]
    append png [::workshop::face::Chunk IDAT [zlib compress $raw]]
    append png [::workshop::face::Chunk IEND ""]
    image create photo $img -data $png -format png
    return $img
}

# Sets the clouds of canvas C: a list of {cx cy size color name}.
proc ::workshop::icon::clouds {c list} {
    variable clouds
    variable canvas $c
    set clouds {}
    foreach cl $list {
        lassign $cl cx cy s col name kind
        set h 7
        foreach ch [split $name ""] { scan $ch %c v; set h [expr {($h * 31 + $v) & 0xffffff}] }
        if {$kind eq ""} { set kind [lindex {orbit rise breathe swirl} [expr {$h % 4}]] }
        set pace [expr {0.6 + ($h >> 3) % 7 * 0.12}]
        set pts {}
        variable style
        if {[info exists style] && $style eq "smoke" && [llength $cl] > 6} {
            foreach {px py} [points [lindex $cl 6]] {
                lappend pts [expr {$cx + ($px - 50) * $s * 0.8 / 100.0}] [expr {$cy + ($py - 50) * $s * 0.8 / 100.0}]
            }
        }
        lappend clouds [list $cx $cy $s [Puff $col] $kind $pace [expr {($h >> 6) % 628 / 100.0}] $pts]
    }
    variable made
    if {![info exists made]} {
        set made 1
        ztk::draw create ::workshop::icon::layer
        ztk::draw create ::workshop::icon::full
        image create photo ::workshop::icon::half
    }
    $c delete smoke
    $c create picture 0 0 -picture ::workshop::icon::full -tags smoke
    $c lower smoke
    bind $c <Motion> {::workshop::icon::hand %x %y}
    bind $c <B1-Motion> {::workshop::icon::hand %x %y; catch ::workshop::ui::dragged}
    bind $c <Leave> {lset ::workshop::icon::hand 2 [expr {[clock milliseconds] - 1500}]}
    Tick
}

proc ::workshop::icon::Tick {} {
    variable after
    variable canvas
    after cancel $after
    if {![winfo exists $canvas] || ![winfo ismapped $canvas]} { set after ""; return }
    Frame
    # Faster while a hand moves, so the wisp follows it.
    variable hand
    set after [after [expr {[clock milliseconds] - [lindex $hand 2] < 2000 ? 40 : 125}] ::workshop::icon::Tick]
}

proc ::workshop::icon::Frame {} {
    variable clouds
    variable canvas
    variable hand
    lassign $hand hx hy hwhen
    set live [expr {max(0.0, 1.0 - ([clock milliseconds] - $hwhen) / 2000.0)}]
    # Slow, so that one sees the smoke is alive only when one looks.
    set t [expr {[clock milliseconds] / 6000.0}]
    set w [winfo width $canvas]
    set h [winfo height $canvas]
    ztk::draw clear ::workshop::icon::layer
    foreach cl $clouds {
        lassign $cl cx cy s img kind pace ph pts
        set tt [expr {$t * $pace + $ph}]
        # The shape, drawn in small dense puffs that breathe on their place.
        set j 0
        foreach {px py} $pts {
            set jx [expr {$px + $s * 0.02 * sin($tt * 3 + $j)}]
            set jy [expr {$py + $s * 0.02 * cos($tt * 2.6 + $j * 1.3)}]
            if {$live > 0} {
                set d [expr {hypot($hx - $jx, $hy - $jy)}]
                set pull [expr {$live * 0.5 * exp(-$d / ($s * 0.6))}]
                set jx [expr {$jx + ($hx - $jx) * $pull}]
                set jy [expr {$jy + ($hy - $jy) * $pull}]
            }
            set rr [expr {$s * 0.085}]
            ztk::draw image ::workshop::icon::layer $img [expr {($jx - $rr) / 2.0}] [expr {($jy - $rr) / 2.0}] $rr $rr -opacity [expr {0.75 + 0.2 * sin($tt * 2 + $j)}]
            incr j
        }
        for {set i 0} {$i < 9} {incr i} {
            set a [expr {$i * 0.698 + $ph}]
            switch -- $kind {
                orbit {
                    set r [expr {$s * (0.3 + 0.06 * sin($tt * 1.3 + $i))}]
                    set x [expr {$cx + $r * cos($a + $tt * 0.5)}]
                    set y [expr {$cy + $r * 0.8 * sin($a + $tt * 0.5)}]
                }
                rise {
                    set f [expr {fmod($tt * 0.25 + $i / 9.0, 1.0)}]
                    set x [expr {$cx + $s * (0.15 + 0.25 * $f) * sin($f * 7 + $i)}]
                    set y [expr {$cy + $s * (0.35 - 0.85 * $f)}]
                }
                fall {
                    # Sand through an hourglass: down the middle, and a
                    # heap that grows at the bottom.
                    set f [expr {fmod($tt * 0.35 + $i / 9.0, 1.0)}]
                    set x [expr {$cx + $s * 0.05 * sin($i * 2.3 + $f * 3)}]
                    set y [expr {$cy + $s * (-0.4 + 0.85 * $f)}]
                }
                drift {
                    # Clouds that pass from left to right.
                    set f [expr {fmod($tt * 0.12 + $i / 9.0, 1.0)}]
                    set x [expr {$cx + $s * (-0.55 + 1.1 * $f)}]
                    set y [expr {$cy + $s * (0.18 * sin($i * 1.7) - 0.05)}]
                }
                pulse {
                    # Rings that go out on the beat.
                    set f [expr {fmod($tt * 0.9 + ($i % 3) / 3.0, 1.0)}]
                    set x [expr {$cx + $s * (0.15 + 0.4 * $f) * cos($a)}]
                    set y [expr {$cy + $s * (0.15 + 0.4 * $f) * sin($a)}]
                }
                bounce {
                    # A ball between two paddles: the puffs are its trail.
                    set f [expr {$tt * 0.8 - $i * 0.05}]
                    set x [expr {$cx + $s * 0.4 * (2 * abs(fmod($f, 2.0) - 1) - 1)}]
                    set y [expr {$cy + $s * 0.28 * sin($f * 2.3)}]
                }
                twinkle {
                    # Stars: still points that come and go.
                    set x [expr {$cx + $s * 0.55 * sin($i * 12.9898 + $ph)}]
                    set y [expr {$cy + $s * 0.45 * cos($i * 78.233 + $ph)}]
                }
                breathe {
                    set k [expr {0.3 + 0.1 * sin($tt * 1.1)}]
                    set x [expr {$cx + $s * $k * cos($a)}]
                    set y [expr {$cy + $s * $k * sin($a)}]
                }
                default {
                    set r [expr {$s * (0.12 + 0.035 * $i)}]
                    set x [expr {$cx + $r * cos($a * 2 + $tt * (1.2 - $i * 0.08))}]
                    set y [expr {$cy + $r * sin($a * 2 + $tt * (1.2 - $i * 0.08))}]
                }
            }
            # The wisp: puffs near the hand lean to it, the near ones most.
            if {$live > 0} {
                set d [expr {hypot($hx - $x, $hy - $y)}]
                set pull [expr {$live * 0.55 * exp(-$d / ($s * 0.9))}]
                set x [expr {$x + ($hx - $x) * $pull}]
                set y [expr {$y + ($hy - $y) * $pull}]
            }
            set rx [expr {$s * (0.3 + 0.08 * sin($tt * 1.7 + $i))}]
            set op [expr {0.3 + 0.14 * sin($tt * 1.3 + $i * 1.9)}]
            switch -- $kind {
                twinkle { set op [expr {0.5 * max(0.0, sin($tt * 2.1 + $i * 2.4))}]; set rx [expr {$rx * 0.55}] }
                pulse { set op [expr {$op * (1.0 - $f)}] }
                bounce { set op [expr {$op * (1.0 - $i / 10.0)}]; set rx [expr {$rx * (0.8 - $i * 0.04)}] }
            }
            ztk::draw image ::workshop::icon::layer $img [expr {($x - $rx) / 2.0}] [expr {($y - $rx * 0.8) / 2.0}] $rx [expr {$rx * 0.8}] -opacity $op
        }
    }
    ztk::draw render ::workshop::icon::layer ::workshop::icon::half [expr {max(1, $w / 2)}] [expr {max(1, $h / 2)}]
    ztk::draw clear ::workshop::icon::full
    ztk::draw image ::workshop::icon::full ::workshop::icon::half 0 0 $w $h
}
