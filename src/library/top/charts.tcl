# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The charts of the observe panel (ztk top), drawn on a canvas. The same
#! file is in examples/observe-mock/.
#!
#! ztk has no chart widget yet. Each proc here draws one kind of chart
#! into a canvas, at the size of the canvas: a sparkline, a meter, a
#! stacked bar, stacked columns, a line chart with a cursor, and a
#! histogram. A draw deletes the items of the chart and makes them again,
#! so a chart has no state of its own. This file is the draft of the API
#! of the chart widget of the design (docs/dev/observe.md of ztcl).
#!
#! The colors come from the stylesheet. main.tcl reads the tokens of
#! app.css and gives them to `chart::palette`, so the Tcl code has no
#! color, and a change of the scheme is a new `chart::palette` and a new
#! draw.

namespace eval chart {
    variable C
}

# TOKENS is a dict of the variables of the stylesheet, with no "--".
proc chart::palette {tokens} {
    variable C
    array unset C
    array set C $tokens
}

proc chart::color {key} {
    variable C
    if {[info exists C($key)]} { return $C($key) }
    if {[string match *-soft $key] && [info exists C(track)]} { return $C(track) }
    return $key
}

proc chart::size {c} {
    set w [winfo width $c]
    set h [winfo height $c]
    if {$w <= 1} { set w [winfo reqwidth $c] }
    if {$h <= 1} { set h [winfo reqheight $c] }
    list $w $h
}

# A sparkline: a line over an area, with a dot on the last value.
# Options: -color KEY, -max N (default: the max of the values), -area 0|1,
# -dot 0|1, -pad N.
proc chart::spark {c values args} {
    array set o {-color accent -max {} -area 1 -dot 1 -pad 2 -min 0}
    array set o $args
    $c delete chart
    lassign [size $c] w h
    set n [llength $values]
    if {$n < 2} { return }
    set max $o(-max)
    if {$max eq ""} { set max [tcl::mathfunc::max {*}$values] }
    if {$max <= $o(-min)} { set max [expr {$o(-min) + 1}] }
    set p $o(-pad)
    set dx [expr {($w - 2.0 * $p - 3) / ($n - 1)}]
    set pts {}
    set i 0
    foreach v $values {
        set x [expr {$p + $i * $dx}]
        set f [expr {min(1.0, max(0.0, ($v - $o(-min)) / double($max - $o(-min))))}]
        set y [expr {$h - $p - 1 - $f * ($h - 2 * $p - 2)}]
        lappend pts $x $y
        incr i
    }
    set col [color $o(-color)]
    if {$o(-area)} {
        set poly [list $p [expr {$h - $p}] {*}$pts [lindex $pts end-1] [expr {$h - $p}]]
        $c create polygon $poly -fill [color $o(-color)-soft] -outline "" -tags {chart area}
    }
    $c create line $pts -fill $col -width 1.5 -tags {chart line}
    if {$o(-dot)} {
        lassign [lrange $pts end-1 end] x y
        $c create oval [expr {$x - 2.5}] [expr {$y - 2.5}] [expr {$x + 2.5}] [expr {$y + 2.5}] \
            -fill $col -outline "" -tags {chart dot}
    }
}

# A meter: a track with a fill. LEVEL is ok, warn, or bad, or empty for
# the accent color.
proc chart::meter {c frac {level ""}} {
    $c delete chart
    lassign [size $c] w h
    set frac [expr {max(0.0, min(1.0, $frac))}]
    set y0 [expr {($h - 6) / 2.0}]
    $c create rectangle 0 $y0 $w [expr {$y0 + 6}] -fill [color track] -outline "" -tags chart
    set key [expr {$level eq "" ? "accent" : $level}]
    if {$frac > 0} {
        $c create rectangle 0 $y0 [expr {max(2, $frac * $w)}] [expr {$y0 + 6}] -fill [color $key] -outline "" -tags chart
    }
}

# A horizontal stacked bar. SEGS is a list of {VALUE COLOR-KEY}. A gap of
# 2 pixels separates two segments.
proc chart::stack {c segs {total {}}} {
    $c delete chart
    lassign [size $c] w h
    if {$total eq ""} {
        set total 0.0
        foreach s $segs { set total [expr {$total + [lindex $s 0]}] }
    }
    if {$total <= 0} {
        $c create rectangle 0 0 $w $h -fill [color track] -outline "" -tags chart
        return
    }
    set x 0.0
    foreach s $segs {
        lassign $s v key
        set sw [expr {$v / $total * $w}]
        if {$sw >= 1} {
            $c create rectangle $x 0 [expr {$x + $sw - 2}] $h -fill [color $key] -outline "" -tags [list chart seg-$key]
        }
        set x [expr {$x + $sw}]
    }
    if {$x < $w - 1} {
        $c create rectangle $x 0 $w $h -fill [color track] -outline "" -tags chart
    }
}

# Stacked columns, one for each frame: ROWS is a list of lists of stage
# times in ms, KEYS the color of each stage. A dashed line marks the
# budget of a frame. SEL is the index of a marked column, or -1.
proc chart::columns {c rows keys budget {sel -1}} {
    $c delete chart
    lassign [size $c] w h
    set n [llength $rows]
    if {!$n} { return }
    set top 8
    set bot 16
    set left 4
    set right 52
    set max [expr {$budget * 1.25}]
    foreach r $rows { set max [expr {max($max, [tcl::mathop::+ {*}$r] * 1.05)}] }
    set ph [expr {$h - $top - $bot}]
    set cw [expr {($w - $left - $right) / double($n)}]
    set bw [expr {max(1.0, $cw - 2)}]
    set i 0
    foreach r $rows {
        set x [expr {$left + $i * $cw}]
        set y [expr {$top + $ph}]
        if {$i == $sel} {
            $c create rectangle [expr {$x - 1}] $top [expr {$x + $bw + 1}] [expr {$top + $ph}] -fill [color accent-soft] -outline "" -tags chart
        }
        foreach v $r k $keys {
            set bh [expr {$v / $max * $ph}]
            $c create rectangle $x [expr {$y - $bh}] [expr {$x + $bw}] $y -fill [color $k] -outline "" -tags [list chart col col$i]
            set y [expr {$y - $bh}]
        }
        incr i
    }
    set by [expr {$top + $ph - $budget / $max * $ph}]
    $c create line $left $by [expr {$w - $right + 2}] $by -fill [color bad] -dash {4 3} -tags chart
    $c create text [expr {$w - 2}] $by -text [format "%.1f ms" $budget] -anchor e -fill [color muted] -font ChartFont -tags chart
    $c create line $left [expr {$top + $ph}] [expr {$w - $right + 2}] [expr {$top + $ph}] -fill [color grid] -tags chart
    $c create text $left [expr {$h - 2}] -text "older" -anchor sw -fill [color faint] -font ChartFont -tags chart
    $c create text [expr {$w - $right}] [expr {$h - 2}] -text "newest" -anchor se -fill [color faint] -font ChartFont -tags chart
}

# A line chart. SERIES is a list of {COLOR-KEY VALUES LABEL ?AREA?}, all
# of one length. AREA 1 fills the area under the line. Options: -max,
# -fmt (a command prefix that formats an axis value), -cursor INDEX (a vertical line), -marks {INDEX ...} (ticks at
# the bottom, such as collections), -grid N, -legend 0|1, -area 0|1.
proc chart::lines {c series args} {
    array set o {-max {} -fmt {format %.0f} -cursor -1 -marks {} -grid 3 -legend 1 -area 0 -right 52 -live 1}
    array set o $args
    $c delete chart
    lassign [size $c] w h
    set top [expr {$o(-legend) ? 18 : 6}]
    set bot 6
    set left 6
    set right $o(-right)
    set max $o(-max)
    if {$max eq ""} {
        set max 1
        foreach s $series { set max [expr {max($max, [tcl::mathfunc::max {*}[lindex $s 1]])}] }
        set max [nice [expr {$max * 1.1}]]
    }
    set pw [expr {$w - $left - $right}]
    set ph [expr {$h - $top - $bot}]
    for {set g 0} {$g <= $o(-grid)} {incr g} {
        set y [expr {$top + $ph - $g * $ph / double($o(-grid))}]
        $c create line $left $y [expr {$left + $pw}] $y -fill [color grid] -tags chart
        $c create text [expr {$w - 4}] $y -text [{*}$o(-fmt) [expr {$max * $g / double($o(-grid))}]] \
            -anchor e -fill [color muted] -font ChartFont -tags chart
    }
    set lx $left
    foreach s $series {
        lassign $s key values label area
        if {$area eq ""} { set area $o(-area) }
        set n [llength $values]
        if {$n < 2} { continue }
        set dx [expr {$pw / double($n - 1)}]
        set pts {}
        set i 0
        foreach v $values {
            lappend pts [expr {$left + $i * $dx}] [expr {$top + $ph - min(1.0, $v / double($max)) * $ph}]
            incr i
        }
        if {$area} {
            $c create polygon [list $left [expr {$top + $ph}] {*}$pts [lindex $pts end-1] [expr {$top + $ph}]] \
                -fill [color $key-soft] -outline "" -tags chart
        }
        $c create line $pts -fill [color $key] -width 1.5 -tags chart
        if {$o(-legend) && $label ne ""} {
            $c create rectangle $lx 5 [expr {$lx + 8}] 13 -fill [color $key] -outline "" -tags chart
            set t [$c create text [expr {$lx + 12}] 9 -text $label -anchor w -fill [color muted] -font ChartFont -tags chart]
            set lx [expr {[lindex [$c bbox $t] 2] + 14}]
        }
    }
    set n [llength [lindex $series 0 1]]
    if {$n > 1} {
        set dx [expr {$pw / double($n - 1)}]
        foreach m $o(-marks) {
            set x [expr {$left + $m * $dx}]
            $c create line $x [expr {$top + $ph - 5}] $x [expr {$top + $ph}] -fill [color warn] -width 2 -tags chart
        }
        if {$o(-cursor) >= 0} {
            set x [expr {$left + $o(-cursor) * $dx}]
            $c create line $x $top $x [expr {$top + $ph}] -fill [color cursor] -width 1.5 -tags {chart cursor}
            $c create polygon [expr {$x - 4}] $top [expr {$x + 4}] $top $x [expr {$top + 5}] -fill [color cursor] -outline "" -tags {chart cursor}
        }
    }
}

# A histogram with a label under each bar. HOT is the index of the first
# bucket that counts as slow: its bars get the warn color.
proc chart::hist {c counts labels {hot 4}} {
    $c delete chart
    lassign [size $c] w h
    set n [llength $counts]
    set max [expr {max(1, [tcl::mathfunc::max {*}$counts])}]
    set top 14
    set bot 18
    set ph [expr {$h - $top - $bot}]
    set cw [expr {$w / double($n)}]
    set i 0
    foreach v $counts l $labels {
        set x [expr {$i * $cw + 6}]
        set bh [expr {max(1.0, $v / double($max) * $ph)}]
        set key [expr {$i >= $hot ? "warn" : "accent"}]
        $c create rectangle $x [expr {$top + $ph - $bh}] [expr {$x + $cw - 12}] [expr {$top + $ph}] -fill [color $key] -outline "" -tags chart
        $c create text [expr {$x + ($cw - 12) / 2}] [expr {$top + $ph - $bh - 2}] -text [fmt::si $v] -anchor s -fill [color muted] -font ChartFont -tags chart
        $c create text [expr {$x + ($cw - 12) / 2}] [expr {$h - 2}] -text $l -anchor s -fill [color muted] -font ChartFont -tags chart
        incr i
    }
    $c create line 0 [expr {$top + $ph}] $w [expr {$top + $ph}] -fill [color grid] -tags chart
}

# A small picture of the window of the observed app: a bar, a list with
# a dirty region, a side pane, and a status line.
proc chart::thumb {c {dirty 1}} {
    $c delete chart
    lassign [size $c] w h
    $c create rectangle 0 0 [expr {$w - 1}] [expr {$h - 1}] -fill [color card] -outline [color grid] -tags chart
    $c create rectangle 0 0 [expr {$w - 1}] 14 -fill [color track] -outline "" -tags chart
    foreach x {8 16 24} { $c create oval [expr {$x - 3}] 4 [expr {$x + 3}] 10 -fill [color faint] -outline "" -tags chart }
    $c create rectangle [expr {$w * 0.45}] 4 [expr {$w - 8}] 10 -fill [color card] -outline "" -tags chart
    set lw [expr {$w * 0.62}]
    for {set y 22} {$y < $h - 18} {incr y 9} {
        $c create rectangle 8 $y [expr {$lw - 6}] [expr {$y + 5}] -fill [color grid] -outline "" -tags chart
    }
    $c create rectangle $lw 20 [expr {$w - 8}] [expr {$h - 18}] -fill [color accent-soft] -outline "" -tags chart
    for {set i 0} {$i < 8} {incr i} {
        set x0 [expr {$lw + 6 + $i * ($w - $lw - 20) / 8.0}]
        set bh [expr {8 + (($i * 7) % 5) * 5}]
        $c create rectangle $x0 [expr {$h - 24 - $bh}] [expr {$x0 + 4}] [expr {$h - 24}] -fill [color accent] -outline "" -tags chart
    }
    $c create rectangle 0 [expr {$h - 12}] [expr {$w - 1}] [expr {$h - 1}] -fill [color track] -outline "" -tags chart
    if {$dirty} {
        $c create rectangle 5 19 [expr {$lw - 3}] [expr {$h - 15}] -outline [color bad] -width 2 -dash {3 2} -tags chart
        $c create text 10 [expr {$h - 17}] -text ".main.list" -anchor sw -fill [color bad] -font ChartFont -tags chart
    }
}

# A round number at or above N for the top of an axis.
proc chart::nice {n} {
    if {$n <= 0} { return 1 }
    set e [expr {10 ** int(floor(log10($n)))}]
    foreach m {1 1.5 2 2.5 3 4 5 6 8 10} {
        if {$m * $e >= $n} { return [expr {$m * $e}] }
    }
    return [expr {10 * $e}]
}
