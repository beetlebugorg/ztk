# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! Architecture map: a program as folders that you open.
#!
#! The first page has a folder for each part of the program and the arrows
#! between them. A click opens a folder until it is the page, and its own
#! parts are in it. Escape, the path at the top, or a click beside the
#! folder closes it again. build.tcl makes the data file from a short
#! description and the source tree, and checks that the description is true.
#!
#!   ztk --allow file,channels main.tcl ?-data FILE? ?-size WxH? ?-at PATH? ?-test FILE?
#!
#! How it draws: one canvas, drawn again for each frame. `layout` gives each
#! box of a level a place on the stage. It is the way of Sugiyama: the
#! arrows with a text give the column of a box, an arrow over more than one
#! column gets a free slot in each column between, and the slots go in the
#! order that crosses the fewest arrows. An arrow that goes back to an
#! earlier box has its place as if it went forward, with the head at the
#! other end. A column that is too high gives boxes to the other side of
#! their neighbor. A level with no arrows is a grid. `draw` shows one level, and `move`
#! shows the way between a level (t = 0) and a folder in it (t = 1): the
#! folder goes from its place to the stage, its small sheets go to their
#! places, and the other folders move away with it as with a camera.

namespace eval map {
    variable here [file dirname [info script]]
    variable at /
    variable hot ""
    variable moving 0
    variable colors {}
    variable layouts {}
}

proc map::opt {name default} {
    set i [lsearch -exact $::argv $name]
    if {$i < 0} { return $default }
    lindex $::argv $i+1
}

proc map::slurp file {
    set f [open $file]
    fconfigure $f -encoding utf-8
    try { read $f } finally { close $f }
}

# ---- the data ----

proc map::box {path key} { dict get $::map::data boxes $path $key }
proc map::join1 {up name} { expr {$up eq "/" ? $name : "$up/$name"} }
proc map::up path {
    if {[string first / $path] < 1} { return / }
    string range $path 0 [string last / $path]-1
}
proc map::kids path { lmap k [box $path kids] { join1 $path $k } }
proc map::commas n {
    while {[regsub {^(\d+)(\d{3})} $n {\1,\2} n]} {}
    return $n
}
proc map::count path {
    set f [box $path files]
    set t [box $path tests]
    return "$f file[expr {$f == 1 ? "" : "s"}]  \u00b7  [commas [box $path lines]] lines  \u00b7  [commas $t] test[expr {$t == 1 ? "" : "s"}]"
}

# ---- the colors of app.css ----

proc map::read_colors {} {
    variable css
    variable colors
    set dark [string first "@media" $css]
    set text [string range $css 0 $dark-1]
    if {[ztk::style scheme] eq "dark"} { append text [string range $css $dark end] }
    foreach {- k v} [regexp -all -inline -- {--([a-z-]+):\s*(#[0-9a-f]+);} $text] { dict set colors $k $v }
}

# A color with an alpha from 0 to 1.
proc map::color {name {a 1.0}} {
    set c [dict get $::map::colors $name]
    if {$a >= 1} { return $c }
    format "%s%02x" $c [expr {int(255 * max($a, 0.0) + 0.5)}]
}

# The color between two names.
proc map::between {a b t} {
    scan [dict get $::map::colors $a] "#%2x%2x%2x" r g b1
    scan [dict get $::map::colors $b] "#%2x%2x%2x" x y z
    format "#%02x%02x%02x" [expr {int($r + ($x - $r) * $t)}] [expr {int($g + ($y - $g) * $t)}] [expr {int($b1 + ($z - $b1) * $t)}]
}

# ---- the places of the boxes ----

# The stage: the open folder below its tab, in the canvas.
proc map::stage {} {
    list 28 60 [expr {[winfo width .map] - 28}] [expr {[winfo height .map] - 24}]
}

# The lines of a text at a width.
proc map::lines {font width text} {
    set out {}
    set line ""
    foreach w [split $text] {
        set more [expr {$line eq "" ? $w : "$line $w"}]
        if {$line ne "" && [font measure $font $more] > $width} {
            lappend out $line
            set line $w
        } else {
            set line $more
        }
    }
    lappend out $line
}

# The numbers of the arrows that go back to a box on the way from N.
proc map::walk {n flow name} {
    upvar 1 $name state
    set state($n) 1
    set out {}
    set i -1
    foreach e $flow {
        incr i
        lassign $e a b
        if {$a ne $n} continue
        if {$state($b) == 1} {
            lappend out $i
        } elseif {!$state($b)} {
            set out [concat $out [walk $b $flow state]]
        }
    }
    set state($n) 2
    return $out
}

# The files of a box with no boxes of its own, for its sheet, the largest
# first. The first page has none.
proc map::names path {
    if {[up $path] eq "/" || [llength [box $path kids]]} { return {} }
    set l [box $path names]
    if {[llength $l] <= 5} { return $l }
    concat [lrange $l 0 3] [list [list "[expr {[llength $l] - 4}] more" ""]]
}

proc map::layout path {
    variable layouts
    lassign [stage] x0 y0 x1 y1
    set key [list $path $x0 $y0 $x1 $y1]
    if {[dict exists $layouts $key]} { return [dict get $layouts $key] }
    set names [box $path kids]
    set flow [lsearch -all -inline -not -index 2 -exact [box $path arrows] ""]

    # A walk from box to box finds the arrows that go back to a box on the
    # way. They are turned here, and `back` says so.
    foreach n $names { set state($n) 0 }
    set turned {}
    foreach n $names { if {!$state($n)} { set turned [concat $turned [walk $n $flow state]] } }
    set l {}
    set i 0
    foreach e $flow {
        lassign $e a b text
        lappend l [expr {$i in $turned ? [list $b $a $text 1] : [list $a $b $text 0]}]
        incr i
    }
    set flow $l

    # The column: one more than the last box that has an arrow to it.
    foreach n $names { set col($n) 0 }
    foreach - $names {
        foreach e $flow {
            lassign $e a b
            if {$col($b) <= $col($a)} { set col($b) [expr {$col($a) + 1}] }
        }
    }
    # A box that nothing comes to stands right before its first arrow.
    foreach n $names {
        if {[lsearch -index 1 -exact $flow $n] >= 0} continue
        set next [lmap e $flow { if {[lindex $e 0] ne $n} continue; expr {$col([lindex $e 1]) - 1} }]
        if {[llength $next]} { set col($n) [tcl::mathfunc::min {*}$next] }
    }
    # A box whose neighbors are all in the column before it can stand on
    # their other side. Boxes go there while their column has more boxes.
    foreach - $names {
        set size {}
        foreach n $names { dict incr size $col($n) }
        set full [lindex [lsort -integer -decreasing -stride 2 -index 1 $size] 0]
        if {[dict get $size $full] < 4} break
        set moved 0
        foreach n [lreverse $names] {
            if {$col($n) != $full} continue
            set near [lsort -unique [concat [lmap e $flow { if {[lindex $e 0] ne $n} continue; set col([lindex $e 1]) }] [lmap e $flow { if {[lindex $e 1] ne $n} continue; set col([lindex $e 0]) }]]]
            if {$near ne [list [expr {$full - 1}]]} continue
            set there [expr {$full - 2}]
            if {([dict exists $size $there] ? [dict get $size $there] : 0) + 1 >= [dict get $size $full]} continue
            set col($n) $there
            set moved 1
            break
        }
        if {!$moved} break
    }
    set least [tcl::mathfunc::min 0 {*}[lmap n $names { set col($n) }]]
    foreach n $names { incr col($n) [expr {-$least}] }
    set flow [lmap e $flow {
        lassign $e a b text back
        expr {$col($a) > $col($b) ? [list $b $a $text [expr {!$back}]] : $e}
    }]
    # With no arrows, the boxes are a grid.
    if {![llength $flow]} {
        set n [llength $names]
        set across [expr {$n <= 3 ? $n : $n <= 6 && $n != 4 ? 3 : $n == 4 ? 2 : 4}]
        set i 0
        foreach n $names { set col($n) [expr {$i % $across}]; incr i }
    }
    set last [tcl::mathfunc::max 0 {*}[lmap n $names { set col($n) }]]
    for {set c 0} {$c <= $last} {incr c} { set slots($c) [lmap n $names { if {$col($n) != $c} continue; set n }] }

    # The free slots of the long arrows. A route is the slots of one arrow.
    set routes {}
    set links {}
    set i 0
    foreach e $flow {
        lassign $e a b text back
        set route [list $a]
        for {set c [expr {$col($a) + 1}]} {$c < $col($b)} {incr c} {
            set s "~$i.$c"
            lappend slots($c) $s
            lappend route $s
        }
        lappend route $b
        for {set k 1} {$k < [llength $route]} {incr k} { lappend links [lrange $route $k-1 $k] }
        lappend routes [list $a $b $text $route $back]
        incr i
    }

    # The order in a column: each slot goes near the middle of its links.
    for {set c 0} {$c <= $last} {incr c} { set k 0; foreach s $slots($c) { set rank($s) [expr {$k - ([llength $slots($c)] - 1) / 2.0}]; incr k } }
    for {set turn 0} {$turn < 12} {incr turn} {
        for {set j 0} {$j <= $last} {incr j} {
            set c [expr {$turn % 2 ? $last - $j : $j}]
            set l {}
            foreach s $slots($c) {
                set near [lmap e $links { if {$s eq [lindex $e 0]} { set rank([lindex $e 1]) } elseif {$s eq [lindex $e 1]} { set rank([lindex $e 0]) } else continue }]
                lappend l [list $s [expr {[llength $near] ? double([tcl::mathop::+ {*}$near]) / [llength $near] : $rank($s)}]]
            }
            set slots($c) [lmap p [lsort -real -index 1 $l] { lindex $p 0 }]
            set k 0
            foreach s $slots($c) { set rank($s) [expr {$k - ([llength $slots($c)] - 1) / 2.0}]; incr k }
        }
    }

    # The sizes. The gap has room for the longest text of an arrow.
    set gap 44
    foreach e $flow { set gap [expr {max($gap, min(150, [font measure MapSmall [lindex $e 2]] + 40))}] }
    set pad [expr {$path eq "/" ? 0 : 28}]
    set wide [expr {($x1 - $x0 - 2 * $pad - $last * $gap) / ($last + 1)}]
    set w [expr {max(150, min($last < 3 ? 320 : $path eq "/" ? 230 : 270, $wide))}]
    set left [expr {$x0 + ($x1 - $x0 - ($last + 1) * $w - $last * $gap) / 2}]
    foreach n $names {
        set p [join1 $path $n]
        set high($n) [expr {[llength [lines MapText [expr {$w - 28}] [box $p says]]] * 19 + 26
            + ([llength [box $p kids]] ? 46 : 0) + ([llength [names $p]] ? [llength [names $p]] * 17 + 14 : 0)}]
    }
    if {![llength $flow]} {
        set most [tcl::mathfunc::max {*}[lmap n $names { set high($n) }]]
        foreach n $names { set high($n) $most }
    }
    # The room between the texts at the top and at the bottom of the page.
    set head 64
    set foot 10
    if {$path ne "/"} {
        lassign [texts $path] lead notes
        set head [expr {36 + 22 * [llength $lead]}]
        set foot [expr {20 + 17 * [llength $notes]}]
    }
    set tall [expr {$y1 - $y0 - $head - $foot}]
    for {set c 0} {$c <= $last} {incr c} {
        set sum 0
        foreach s $slots($c) { incr sum [expr {[info exists high($s)] ? $high($s) + 26 : 26}] }
        set room [expr {($tall - $sum) / double(max([llength $slots($c)], 1))}]
        set each [expr {max(12, min(44, $room))}]
        set all [expr {$sum + ([llength $slots($c)] - 1) * $each}]
        set y [expr {$y0 + $head + ($tall - $all) / 2.0}]
        set x [expr {$left + $c * ($w + $gap)}]
        # A full column goes up beside the title of the page.
        if {$all > $tall && $path eq "/"} { set y [expr {max($y0 - 40, $y1 - $foot - $all)}] }
        foreach s $slots($c) {
            if {[string match ~* $s]} {
                set mid($s) [list $x [expr {$y + 13}] [expr {$x + $w}]]
                set y [expr {$y + 26 + $each}]
            } else {
                # The tab is above the place, 26 pixels high.
                set place($s) [list $x [expr {$y + 26}] [expr {$x + $w}] [expr {$y + 26 + $high($s)}]]
                set y [expr {$y + 26 + $high($s) + $each}]
            }
        }
    }

    # The arrows of one side of a box have a port each, in the order of
    # their other ends.
    foreach side {0 1} {
        foreach n $names {
            set l {}
            set i 0
            foreach r $routes {
                if {[lindex $r $side] eq $n} {
                    set other [lindex $r 3 [expr {$side ? "end-1" : 1}]]
                    lappend l [list $i [expr {[info exists place($other)] ? ([lindex $place($other) 1] + [lindex $place($other) 3]) / 2.0 : [lindex $mid($other) 1]}]]
                }
                incr i
            }
            set k 0
            foreach p [lsort -real -index 1 $l] {
                set port($side,[lindex $p 0]) [expr {($k - ([llength $l] - 1) / 2.0) * 26}]
                incr k
            }
        }
    }
    set arrows {}
    set i 0
    foreach r $routes {
        lassign $r a b text route back
        set pts [list [lindex $place($a) 2] [expr {([lindex $place($a) 1] + [lindex $place($a) 3]) / 2.0 + $port(0,$i)}]]
        foreach s [lrange $route 1 end-1] { lassign $mid($s) sx sy ex; lappend pts $sx $sy $ex $sy }
        lappend pts [lindex $place($b) 0] [expr {([lindex $place($b) 1] + [lindex $place($b) 3]) / 2.0 + $port(1,$i)}]
        # The head stops 3 pixels before the box.
        if {$back} { lset pts 0 [expr {[lindex $pts 0] + 3}] } else { lset pts end-1 [expr {[lindex $pts end-1] - 3}] }
        lappend arrows [list $a $b $text $pts $back]
        incr i
    }
    set boxes {}
    foreach n $names { dict set boxes [join1 $path $n] $place($n) }
    set out [list $boxes $arrows]
    dict set layouts $key $out
    return $out
}

# ---- the drawing ----

# A folder: the tab with the title and the body are one line. A sheet has
# a folded corner in place of the tab.
proc map::folder {rect path fill line shade alpha {width 1}} {
    lassign $rect x0 y0 x1 y1
    set tab [expr {min($x0 + [font measure MapBold [box $path title]] + 28, $x1 - 12)}]
    set pts [list $x0 $y1 $x0 [expr {$y0 - 23}] [expr {$x0 + 3}] [expr {$y0 - 26}] $tab [expr {$y0 - 26}] [expr {$tab + 11}] $y0 $x1 $y0 $x1 $y1]
    shape $pts $fill $line $shade $alpha $width
}

proc map::sheet {rect fill line shade alpha {width 1} {fold 14}} {
    lassign $rect x0 y0 x1 y1
    shape [list $x0 $y0 [expr {$x1 - $fold}] $y0 $x1 [expr {$y0 + $fold}] $x1 $y1 $x0 $y1] $fill $line $shade $alpha $width
    set a [expr {$x1 - $fold}]
    .map create line $a $y0 $a [expr {$y0 + $fold}] $x1 [expr {$y0 + $fold}] -fill [color $line $alpha] -width $width
}

proc map::shape {pts fill line shade alpha width} {
    set below {}
    foreach {x y} $pts { lappend below [expr {$x + 2}] [expr {$y + 3}] }
    .map create polygon $below -fill [color $shade $alpha] -outline {}
    .map create polygon $pts -fill [expr {[string index $fill 0] eq "#" ? $fill : [color $fill $alpha]}] -outline [color $line $alpha] -width $width
}

proc map::text {x y anchor font fill alpha text} {
    if {$alpha <= 0.02} return
    .map create text $x $y -anchor $anchor -font $font -fill [color $fill $alpha] -text $text
}

proc map::mix {a b t} { lmap x $a y $b { expr {$x + ($y - $x) * $t} } }
proc map::ramp {t from to} { expr {min(1.0, max(0.0, ($t - $from) / double($to - $from)))} }

# The places of the small sheets in the body of a folder.
proc map::minis {path rect} {
    lassign $rect x0 y0 x1 y1
    set kids [kids $path]
    set n [llength $kids]
    if {!$n} { return {} }
    set w [expr {min(34.0, ($x1 - $x0 - 28 - ($n - 1) * 7) / double($n))}]
    set out {}
    set x [expr {$x0 + 14}]
    foreach k $kids {
        dict set out $k [list $x [expr {$y1 - 48}] [expr {$x + $w}] [expr {$y1 - 14}]]
        set x [expr {$x + $w + 7}]
    }
    return $out
}

# One closed box with its texts.
proc map::closed {path rect alpha} {
    variable hot
    lassign $rect x0 y0 x1 y1
    set on [expr {$path eq $hot}]
    set near [expr {$hot ne "" && [up $hot] eq [up $path] && [lindex [split $path /] end] in [concat [box $hot uses] [box $hot usedby]]}]
    set line [expr {$on || $near ? "accent" : [llength [box $path kids]] ? "folder-line" : "line"}]
    set width [expr {$on ? 2 : 1}]
    if {[llength [box $path kids]]} {
        folder $rect $path folder $line folder-shade $alpha $width
        text [expr {$x0 + 14}] [expr {$y0 - 10}] w MapBold [expr {$on ? "accent" : "fg"}] $alpha [box $path title]
        set y [expr {$y0 + 12}]
        dict for {k r} [minis $path $rect] { sheet $r sheet $line folder-shade $alpha 1 7 }
    } else {
        sheet [list $x0 [expr {$y0 - 26}] $x1 $y1] sheet $line shade $alpha $width
        text [expr {$x0 + 14}] [expr {$y0 - 8}] w MapBold [expr {$on ? "accent" : "fg"}] $alpha [box $path title]
        set y [expr {$y0 + 14}]
    }
    foreach l [lines MapText [expr {$x1 - $x0 - 28}] [box $path says]] {
        text [expr {$x0 + 14}] $y nw MapText fg $alpha $l
        set y [expr {$y + 19}]
    }
    set y [expr {$y1 - 8 - [llength [names $path]] * 17}]
    if {[llength [names $path]] && $alpha > 0.02} {
        .map create line [expr {$x0 + 14}] [expr {$y - 5}] [expr {$x1 - 14}] [expr {$y - 5}] -fill [color line [expr {$alpha * 0.4}]]
    }
    foreach f [names $path] {
        text [expr {$x0 + 14}] $y nw MapSmall [expr {[lindex $f 1] eq "" ? "muted" : "fg"}] $alpha [file tail [lindex $f 0]]
        if {[lindex $f 1] ne ""} { text [expr {$x1 - 14}] $y ne MapSmall muted $alpha [commas [lindex $f 1]] }
        set y [expr {$y + 17}]
    }
}

# The curve through the points of an arrow, flat at each point. The first
# and the last 14 pixels are straight, so the head of the arrow is flat too.
proc map::curve pts {
    lassign [lrange $pts end-1 end] ex ey
    lassign $pts sx sy
    set out [list $sx $sy [expr {$sx + 14}] $sy]
    foreach {x y} [lreplace [lrange $pts 2 end] end-1 end [expr {$ex - 14}] $ey] {
        lassign [lrange $out end-1 end] a b
        for {set i 1} {$i <= 16} {incr i} {
            set t [expr {$i / 16.0}]
            lappend out [expr {$a + ($x - $a) * $t}] [expr {$b + ($y - $b) * $t * $t * (3 - 2 * $t)}]
        }
    }
    lappend out $ex $ey
}

proc map::arrows {path list alpha paper} {
    variable hot
    if {$alpha <= 0.02} return
    foreach e $list {
        lassign $e a b text pts back
        set on [expr {$hot in [list [join1 $path $a] [join1 $path $b]]}]
        set c [expr {$on ? "accent" : "flow"}]
        .map create line [curve $pts] -fill [color $c $alpha] -width [expr {$on ? 3 : 2}] -arrow [expr {$back ? "first" : "last"}] -arrowshape {11 12 5} -joinstyle round
    }
    # The texts are over all lines, on a piece of the paper.
    foreach e $list {
        lassign $e a b text pts back
        set pair [expr {[llength [lsearch -all $list [list $a $b *]]] > 1}]
        set on [expr {$hot in [list [join1 $path $a] [join1 $path $b]]}]
        lassign $pts x0 y0 x1 y1
        # The texts of two arrows between the same boxes are not side by side.
        set t [expr {!$pair ? 0.5 : $back == ($y1 < $y0) ? 0.42 : 0.78}]
        set x [expr {($x0 + $x1) / 2.0 + ($back ? 3 : -3)}]
        set y [expr {$y0 + ($y1 - $y0) * $t}]
        if {$pair} { set x [expr {$x + ($t - 0.5) * 0.7 * ($x1 - $x0 - 28)}] }
        set l [lines MapSmall 112 $text]
        set half [expr {[tcl::mathfunc::max {*}[lmap k $l { font measure MapSmall $k }]] / 2.0 + 4}]
        set tall [expr {[llength $l] * 8 + 2}]
        .map create rectangle [expr {$x - $half}] [expr {$y - $tall}] [expr {$x + $half}] [expr {$y + $tall}] -fill [color $paper $alpha] -outline {}
        foreach k $l {
            text $x [expr {$y - $tall + 10}] center MapSmall [expr {$on ? "accent" : "fg"}] $alpha $k
            set y [expr {$y + 16}]
        }
    }
}

# The head of an open folder, below its tab, or of the first page.
proc map::head {path alpha} {
    lassign [stage] x0 y0 x1 y1
    if {$alpha <= 0.02} return
    if {$path eq "/"} {
        text $x0 [expr {$y0 - 14}] w MapHuge fg $alpha [dict get $::map::data says]
        text $x0 [expr {$y0 + 16}] w MapText muted $alpha "Open a folder to see what is in it. Escape goes back."
    } else {
        lassign [texts $path] lead notes
        set y [expr {$y0 + 26}]
        foreach l $lead { text [expr {$x0 + 28}] $y w MapLead fg $alpha $l; incr y 22 }
        set y [expr {$y1 - 5 - 17 * [llength $notes]}]
        foreach l $notes { text [expr {$x0 + 28}] $y w MapSmall muted $alpha $l; incr y 17 }
    }
}

# The lines at the top and at the bottom of an open folder.
proc map::texts path {
    lassign [stage] x0 y0 x1 y1
    set width [expr {$x1 - $x0 - 56}]
    set notes {}
    foreach {key word} {uses "Uses" usedby "Used by"} {
        set names [lmap n [box $path $key] { box [join1 [up $path] $n] title }]
        if {[llength $names]} { set notes [concat $notes [lines MapSmall $width "$word: [join $names {, }]"]] }
    }
    list [lines MapLead [expr {min($width, 860)}] [box $path says]] $notes
}

# The open folder PATH, at a place.
proc map::opened {path rect t} {
    lassign $rect x0 y0 x1 y1
    folder $rect $path [between folder folder-open $t] folder-line folder-shade 1.0
    text [expr {$x0 + 14}] [expr {$y0 - 10}] w MapBold fg 1.0 [box $path title]
}

proc map::draw {} {
    variable at
    variable hot
    # The facts of the box below the pointer, else of the page.
    .bar.count configure -text [expr {$hot eq "" ? [count $at] : "[box $hot title]:  [count $hot]"}]
    .map delete all
    lassign [layout $at] boxes arrows
    if {$at ne "/"} { opened $at [stage] 1.0 }
    head $at 1.0
    arrows $at $arrows 1.0 [expr {$at eq "/" ? "bg" : "folder-open"}]
    dict for {p r} $boxes { closed $p $r 1.0 }
}

# A place between A in the box AT and B in the box BT, in the box NOW. The
# parts of the width and the height move, so the place stays in the box.
proc map::within {a at b bt now t} {
    set out {}
    foreach i {0 1 2 3} {
        set k [expr {$i % 2}]
        set p [expr {([lindex $a $i] - [lindex $at $k]) / double([lindex $at $k+2] - [lindex $at $k])}]
        set q [expr {([lindex $b $i] - [lindex $bt $k]) / double([lindex $bt $k+2] - [lindex $bt $k])}]
        lappend out [expr {[lindex $now $k] + ($p + ($q - $p) * $t) * ([lindex $now $k+2] - [lindex $now $k])}]
    }
    return $out
}

# One frame between the level UP (t = 0) and its folder PATH (t = 1).
proc map::between_levels {path t} {
    .map delete all
    set up [up $path]
    lassign [layout $up] boxes arrows
    lassign [layout $path] kids inner
    set from [dict get $boxes $path]
    set to [stage]
    set rect [mix $from $to $t]
    if {$up ne "/"} { opened $up $to 1.0 }
    set out [expr {1 - [ramp $t 0 0.55]}]
    head $up $out
    arrows $up $arrows [expr {1 - [ramp $t 0 0.25]}] [expr {$up eq "/" ? "bg" : "folder-open"}]
    # The other boxes keep their place beside the folder that grows.
    lassign $from fx0 fy0 fx1 fy1
    lassign $rect rx0 ry0 rx1 ry1
    set sx [expr {($rx1 - $rx0) / double($fx1 - $fx0)}]
    set sy [expr {($ry1 - $ry0) / double($fy1 - $fy0)}]
    if {$out > 0.02} {
        dict for {p r} $boxes {
            if {$p eq $path} continue
            lassign $r x0 y0 x1 y1
            set x [expr {$rx0 + ($x0 - $fx0) * $sx}]
            set y [expr {$ry0 + ($y0 - $fy0) * $sy}]
            closed $p [list $x $y [expr {$x + ($x1 - $x0)}] [expr {$y + ($y1 - $y0)}]] $out
        }
    }
    opened $path $rect $t
    set in [ramp $t 0.6 1]
    set old [expr {1 - [ramp $t 0 0.3]}]
    if {$old > 0.02} {
        set y [expr {$ry0 + 12}]
        foreach l [lines MapText [expr {$fx1 - $fx0 - 28}] [box $path says]] {
            text [expr {$rx0 + 14}] $y nw MapText fg $old $l
            set y [expr {$y + 19}]
        }
    }
    head $path $in
    arrows $path $inner $in folder-open
    set small [minis $path $from]
    dict for {p r} $kids {
        set r2 [within [dict get $small $p] $from [lreplace $r 1 1 [expr {[lindex $r 1] - 26}]] $to $rect $t]
        if {$in < 0.9} { sheet $r2 sheet folder-line folder-shade 1.0 1 [expr {7 + 7 * $t}] }
        if {$in > 0} { closed $p [lreplace $r2 1 1 [expr {[lindex $r2 1] + 26}]] $in }
    }
}

# ---- the moves ----

proc map::go path {
    variable at
    variable moving
    variable hot
    if {$moving || $path eq $at} return
    set hot ""
    if {[up $path] eq $at && $path ne "/"} {
        run $path 1 $path
    } elseif {[up $at] eq $path && $at ne "/"} {
        run $at 0 $path
    } else {
        arrive $path
    }
}

proc map::run {path in goal} {
    variable moving
    if {[ztk::animate reduce]} { arrive $goal; return }
    set moving 1
    bar $goal
    step $path $in $goal [ztk::clock get]
}

proc map::step {path in goal start} {
    set t [expr {([ztk::clock get] - $start) / 420.0}]
    if {$t >= 1} { arrive $goal; return }
    # Slow at both ends.
    set t [expr {$t < 0.5 ? 4 * $t ** 3 : 1 - (2 - 2 * $t) ** 3 / 2}]
    between_levels $path [expr {$in ? $t : 1 - $t}]
    after 12 [list map::step $path $in $goal $start]
}

proc map::arrive path {
    variable at
    variable moving
    set at $path
    set moving 0
    bar $path
    draw
}

# The path at the top. Each part of it is a way back.
proc map::bar path {
    foreach w [winfo children .bar] { destroy $w }
    set l /
    set up ""
    if {$path ne "/"} { foreach p [split $path /] { set up [string trimleft $up/$p /]; lappend l $up } }
    set i 0
    foreach p $l {
        set name [expr {$p eq "/" ? [dict get $::map::data title] : [box $p title]}]
        if {$i} {
            pack [label .bar.s$i -text \u203a] -side left
            ztk::class .bar.s$i add sep
        }
        if {$p eq $path} {
            pack [label .bar.b$i -text $name] -side left
            ztk::class .bar.b$i add now
        } else {
            pack [button .bar.b$i -text $name -command [list map::go $p] -relief flat -borderwidth 0 -highlightthickness 0] -side left
            ztk::class .bar.b$i add crumb
        }
        incr i
    }
    pack [label .bar.count -text [count $path]] -side right -padx 8
    ztk::class .bar.count add count
}

# The box at a point, or "".
proc map::hit {x y} {
    dict for {p r} [lindex [layout $::map::at] 0] {
        lassign $r x0 y0 x1 y1
        if {$x >= $x0 && $x <= $x1 && $y >= $y0 - 26 && $y <= $y1} { return $p }
    }
    return ""
}

proc map::point {x y} {
    variable hot
    variable moving
    if {$moving} return
    set p [hit $x $y]
    if {$p eq $hot} return
    set hot $p
    .map configure -cursor [expr {$p ne "" && [llength [box $p kids]] ? "hand2" : ""}]
    draw
}

proc map::click {x y} {
    variable at
    focus .map
    set p [hit $x $y]
    if {$p ne ""} {
        if {[llength [box $p kids]]} { go $p }
        return
    }
    lassign [stage] x0 y0 x1 y1
    if {$at ne "/" && ($x < $x0 || $x > $x1 || $y < $y0 - 26 || $y > $y1)} { go [up $at] }
}

# The arrow keys go to the nearest box on that side.
proc map::key {dx dy} {
    variable hot
    variable at
    variable moving
    if {$moving} return
    set boxes [lindex [layout $at] 0]
    if {$hot eq ""} { set hot [lindex [dict keys $boxes] 0]; draw; return }
    lassign [dict get $boxes $hot] a b c d
    set best ""
    set far 1e9
    dict for {p r} $boxes {
        lassign $r e f g h
        set x [expr {($e + $g - $a - $c) / 2.0}]
        set y [expr {($f + $h - $b - $d) / 2.0}]
        set on [expr {$x * $dx + $y * $dy}]
        if {$on <= 1} continue
        set way [expr {$on + 2 * abs($x * $dy + $y * $dx)}]
        if {$way < $far} { set far $way; set best $p }
    }
    if {$best ne ""} { set hot $best; draw }
}

proc map::start {} {
    variable here
    set file [opt -data [file join $here map-data.tcl]]
    if {![file exists $file]} {
        puts stderr "archmap: there is no $file. Write it with build.tcl (README.md)."
        exit 1
    }
    variable data [slurp $file]
    variable css [slurp [file join $here app.css]]
    ztk::style load app.css
    font create MapHuge -family Inter -size -26 -weight bold
    font create MapLead -family Inter -size -16
    font create MapBold -family Inter -size -15 -weight bold
    font create MapText -family Inter -size -13
    font create MapSmall -family Inter -size -12
    wm title . "[dict get $data title]: architecture"
    wm geometry . [opt -size 1280x800]
    pack [frame .bar -height 34] -fill x -padx 20 -pady {8 0}
    pack propagate .bar 0
    ztk::class .bar add bar
    pack [canvas .map -highlightthickness 0 -takefocus 1] -fill both -expand 1
    read_colors
    .map configure -background [color bg]
    . configure -background [color bg]
    bind .map <Configure> { if {!$map::moving} { map::draw } }
    bind .map <Motion> { map::point %x %y }
    bind .map <Leave> { map::point -1 -1 }
    bind .map <ButtonRelease-1> { map::click %x %y }
    bind .map <Left> { map::key -1 0 }
    bind .map <Right> { map::key 1 0 }
    bind .map <Up> { map::key 0 -1 }
    bind .map <Down> { map::key 0 1 }
    bind .map <Return> { if {$map::hot ne "" && [llength [map::box $map::hot kids]]} { map::go $map::hot } }
    bind . <Escape> { map::go [map::up $map::at] }
    bind . <<SchemeChanged>> { map::read_colors; .map configure -background [map::color bg]; . configure -background [map::color bg]; map::draw }
    focus .map
    variable at [opt -at /]
    bar $at
}

map::start
if {[set script [map::opt -test ""]] ne ""} { source $script }
