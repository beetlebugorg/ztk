# The first drawing, dusk on a still lake: a sky in bands, stars, a low
# sun, hills, the lake, the path of the sun on the water, and ripples.
# Each part is one group, so a click selects the whole sun or the whole
# hills. The sky, the stars, and the lake are locked. Each band of the sky and the lake is 3 units high over a step of
# 2, so no seam shows between two bands at any zoom. It is no step of the
# history and no change of the document.
namespace eval vector::sample {}

# Makes the shapes IDS one group with the name NAME, when there is more
# than one. With LOCK
# 1 the group is locked, as a backdrop: a click does not take it, and a
# snap goes to the grid and to the other shapes, not to its many edges.
# The eye and the lock of the Layers panel show it and change it.
proc vector::sample::part {c ids name {lock 0}} {
    if {[llength $ids] > 1} { vector::doc::name [vector::doc::group $c $ids] $name }
    if {$lock} { foreach id $ids { $c itemconfigure $id -state disabled } }
}

proc vector::sample::draw {c} {
    # The picture fills the page of 640 by 400.
    set W 640; set H 400; set top 0
    set horizon 250
    # The sky: bands from deep blue at the top to warm peach at the horizon.
    set dark {38 44 82}; set low {244 176 132}
    set ids {}
    for {set y 0} {$y < $horizon} {incr y 2} {
        set f [expr {pow($y / double($horizon), 1.6)}]
        set col [format #%02x%02x%02x {*}[lmap a $dark b $low {expr {int($a + ($b - $a) * $f)}}]]
        lappend ids [vector::doc::add $c rect [list 0 [expr {$top + $y}] $W [expr {$top + $y + 3}]] [dict create fill $col stroke "" width 0 opacity 100]]
    }
    part $c $ids {Sky} 1
    # A few stars, high and faint, at the same places each time.
    expr {srand(7)}
    set ids {}
    for {set i 0} {$i < 40} {incr i} {
        set x [expr {rand() * $W}]; set y [expr {$top + rand() * 110}]
        set r [expr {rand() < 0.15 ? 1.4 : 0.8}]
        lappend ids [vector::doc::add $c ellipse [list [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}]] {fill #f4ecd8 stroke "" width 0 opacity 100}]
    }
    part $c $ids {Stars} 1
    # The sun, low and soft, with two halos.
    set sx 420; set sy [expr {$top + 228}]
    set sun {}
    foreach {r col} {58 #f7c49a 40 #f9d3a8 24 #fde6c2} {
        lappend sun [vector::doc::add $c ellipse [list [expr {$sx-$r}] [expr {$sy-$r}] [expr {$sx+$r}] [expr {$sy+$r}]] [dict create fill $col stroke "" width 0 opacity 100]]
    }
    part $c $sun {Sun}
    # The hills: two layers of smooth outlines.
    set ids {}
    foreach {base amp col s} {236 22 #6b5a7a 1.3 246 14 #4a3f5c 2.1} {
        set pts [list 0 [expr {$top + $horizon}]]
        for {set x 0} {$x <= $W} {incr x 16} {
            lappend pts $x [expr {$top + $base - $amp * (0.6*sin($x/90.0*$s) + 0.4*sin($x/37.0+$s))}]
        }
        lappend pts $W [expr {$top + $horizon}]
        set id [vector::doc::add $c polygon $pts [dict create fill $col stroke "" width 0 opacity 100]]
        $c itemconfigure $id -smooth 1
        lappend ids $id
    }
    part $c $ids {Hills}
    # The lake: the sky again, darker, upside down.
    set ids {}
    for {set y $horizon} {$y < $H} {incr y 2} {
        set f [expr {pow(($y - $horizon) / double($H - $horizon), 0.7)}]
        set col [format #%02x%02x%02x {*}[lmap a $low b {24 28 54} {expr {int($a*0.75 + ($b - $a*0.75) * $f)}}]]
        lappend ids [vector::doc::add $c rect [list 0 [expr {$top + $y}] $W [expr {$top + min($y + 3, $H)}]] [dict create fill $col stroke "" width 0 opacity 100]]
    }
    part $c $ids {Lake} 1
    # The path of the sun on the water: short bright strokes that thin out.
    set ids {}
    for {set i 0} {$i < 26} {incr i} {
        set y [expr {$top + $horizon + 6 + $i * 5.5}]
        set half [expr {6 + $i * 1.8 + rand() * 6}]
        set x [expr {$sx + (rand() - 0.5) * 8}]
        set id [vector::doc::add $c line [list [expr {$x-$half}] $y [expr {$x+$half}] $y] {fill "" stroke #fbd9b0 width 2 opacity 100}]
        $c itemconfigure $id -width [expr {2.2 - $i * 0.06}]
        lappend ids $id
    }
    part $c $ids {Sun Path}
    # Ripples from a stone, slow ellipses.
    set ids {}
    foreach r {10 22 36 52} col {#c9a7a0 #a88f99 #8a7a90 #6f6585} {
        set id [vector::doc::add $c ellipse [list [expr {180-$r*2}] [expr {$top+330-$r*0.4}] [expr {180+$r*2}] [expr {$top+330+$r*0.4}]] [dict create fill "" stroke $col width 1 opacity 100]]
        $c itemconfigure $id -width 1.2
        lappend ids $id
    }
    part $c $ids {Ripples}
    $c history clear
    $c changes get
    ztk::canvas selection $c set $sun
}
