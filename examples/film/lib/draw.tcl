# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-3-Clause
#
# Drawing helpers for the film: colors, rounded rectangles, soft
# shadows, gradients, and small vector icons, all canvas items.

proc lerp {a b t} { expr {$a + ($b - $a) * $t} }
proc hex {r g b} { format #%02x%02x%02x [expr {int(max(0,min(255,$r)))}] [expr {int(max(0,min(255,$g)))}] [expr {int(max(0,min(255,$b)))}] }
proc hsv {h s v} {
    set h [expr {fmod($h + 10.0, 1.0) * 6}]
    set i [expr {int($h)}]; set f [expr {$h - $i}]
    set p [expr {$v*(1-$s)}]; set q [expr {$v*(1-$s*$f)}]; set t [expr {$v*(1-$s*(1-$f))}]
    lassign [lindex [list [list $v $t $p] [list $q $v $p] [list $p $v $t] [list $p $q $v] [list $t $p $v] [list $v $p $q]] $i] r g b
    hex [expr {$r*255}] [expr {$g*255}] [expr {$b*255}]
}

# Rounded rectangles, soft shadows, and gradients for a real look.
proc rrect {c x0 y0 x1 y1 r args} {
    set r [expr {min($r, ($x1-$x0)/2.0, ($y1-$y0)/2.0)}]
    set pts [list [expr {$x0+$r}] $y0 [expr {$x1-$r}] $y0 $x1 $y0 $x1 [expr {$y0+$r}] $x1 [expr {$y1-$r}] $x1 $y1 [expr {$x1-$r}] $y1 [expr {$x0+$r}] $y1 $x0 $y1 $x0 [expr {$y1-$r}] $x0 [expr {$y0+$r}] $x0 $y0]
    $c create polygon $pts -smooth 1 -splinesteps 8 {*}$args
}
proc mix {a b t} {
    scan $a #%2x%2x%2x r1 g1 b1; scan $b #%2x%2x%2x r2 g2 b2
    hex [lerp $r1 $r2 $t] [lerp $g1 $g2 $t] [lerp $b1 $b2 $t]
}
proc shadow {c x0 y0 x1 y1 r bg {depth 10} {dark #000000}} {
    for {set i $depth} {$i > 0} {incr i -2} {
        rrect $c [expr {$x0-$i/2}] [expr {$y0-$i/4+$i/2}] [expr {$x1+$i/2}] [expr {$y1+$i}] [expr {$r+$i}] -fill [mix $bg $dark [expr {0.10 * (1.0 - $i/double($depth+1))}]] -outline ""
    }
}
proc vgrad {c x0 y0 x1 y1 a b {step 4} args} {
    for {set y $y0} {$y < $y1} {incr y $step} {
        $c create rectangle $x0 $y $x1 [expr {min($y1, $y+$step)}] -fill [mix $a $b [expr {($y-$y0)/double($y1-$y0)}]] -outline "" {*}$args
    }
}
proc hgrad {c x0 y0 x1 y1 a b {step 4} args} {
    for {set x $x0} {$x < $x1} {incr x $step} {
        $c create rectangle $x $y0 [expr {min($x1, $x+$step)}] $y1 -fill [mix $a $b [expr {($x-$x0)/double($x1-$x0)}]] -outline "" {*}$args
    }
}
# Small vector icons.
proc icon {c kind x y col {s 1.0}} {
    switch $kind {
        play  { $c create polygon [expr {$x-5*$s}] [expr {$y-7*$s}] [expr {$x+7*$s}] $y [expr {$x-5*$s}] [expr {$y+7*$s}] -fill $col -outline "" }
        pause { $c create rectangle [expr {$x-6*$s}] [expr {$y-7*$s}] [expr {$x-2*$s}] [expr {$y+7*$s}] -fill $col -outline ""; $c create rectangle [expr {$x+2*$s}] [expr {$y-7*$s}] [expr {$x+6*$s}] [expr {$y+7*$s}] -fill $col -outline "" }
        next  { $c create polygon [expr {$x-6*$s}] [expr {$y-6*$s}] [expr {$x+3*$s}] $y [expr {$x-6*$s}] [expr {$y+6*$s}] -fill $col -outline ""; $c create rectangle [expr {$x+3*$s}] [expr {$y-6*$s}] [expr {$x+6*$s}] [expr {$y+6*$s}] -fill $col -outline "" }
        prev  { $c create polygon [expr {$x+6*$s}] [expr {$y-6*$s}] [expr {$x-3*$s}] $y [expr {$x+6*$s}] [expr {$y+6*$s}] -fill $col -outline ""; $c create rectangle [expr {$x-6*$s}] [expr {$y-6*$s}] [expr {$x-3*$s}] [expr {$y+6*$s}] -fill $col -outline "" }
        heart { $c create polygon $x [expr {$y+7*$s}] [expr {$x-8*$s}] [expr {$y-1*$s}] [expr {$x-7*$s}] [expr {$y-7*$s}] [expr {$x-2*$s}] [expr {$y-8*$s}] $x [expr {$y-4*$s}] [expr {$x+2*$s}] [expr {$y-8*$s}] [expr {$x+7*$s}] [expr {$y-7*$s}] [expr {$x+8*$s}] [expr {$y-1*$s}] -smooth 1 -fill $col -outline "" }
        search { $c create oval [expr {$x-6*$s}] [expr {$y-6*$s}] [expr {$x+3*$s}] [expr {$y+3*$s}] -outline $col -width [expr {2*$s}]; $c create line [expr {$x+2*$s}] [expr {$y+2*$s}] [expr {$x+7*$s}] [expr {$y+7*$s}] -fill $col -width [expr {2*$s}] -capstyle round }
        home  { $c create polygon [expr {$x-8*$s}] $y $x [expr {$y-8*$s}] [expr {$x+8*$s}] $y [expr {$x+6*$s}] $y [expr {$x+6*$s}] [expr {$y+7*$s}] [expr {$x-6*$s}] [expr {$y+7*$s}] [expr {$x-6*$s}] $y -fill $col -outline "" }
        dots  { foreach d {-6 0 6} { $c create oval [expr {$x+$d*$s-1.6*$s}] [expr {$y-1.6*$s}] [expr {$x+$d*$s+1.6*$s}] [expr {$y+1.6*$s}] -fill $col -outline "" } }
        lib   { foreach d {-6 -1 4} { $c create rectangle [expr {$x+$d*$s}] [expr {$y-7*$s}] [expr {$x+($d+3)*$s}] [expr {$y+7*$s}] -fill $col -outline "" } }
    }
}

