# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# `ztk::pdfview` (src/pdfview.zig loads this file at its first call): a
# viewer of the pages of a PDF document of `ztcl::pdf`. It is a frame
# with a canvas and two scrollbars. The pages go in a column, each one a
# white rect of the size of its crop box at the zoom, with a gap between
# them. A page gets its picture (`ztk::draw pdfpage`) and a canvas item
# `picture` only when it comes into view, after each scroll and resize:
# a document of many pages costs only the pages that show. A new zoom
# deletes the pictures, and the pages in view build again.
#
# The zoom is `fitwidth` (the widest page fills the width of the canvas),
# `fitpage` (the tallest page fits the height too), or a percent. A fit
# zoom follows each resize of the canvas.
#
# The current page is the page at the middle of the view. Keys: Up and
# Down scroll by a step, Page Up and Page Down by a view, Home and End
# go to the first and the last page, and Control-plus and Control-minus
# zoom by 1.25.

namespace eval ::ztk::priv::pdfview {
    # The state of each view, by path: a dict.
    variable views
    array set views {}
    variable serial 0
}

proc ::ztk::priv::pdfview::fail {code msg} {
    return -code error -errorcode $code $msg
}

proc ::ztk::priv::pdfview::usage {} {
    fail {TCL WRONGARGS} {wrong # args: should be "ztk::pdfview pathName ?-option value ...?"}
}

set ::ztk::priv::pdfview::options {-document -zoom -gap -background -width -height -pagecommand}

proc ::ztk::priv::pdfview::create {args} {
    variable views
    variable serial
    variable options
    if {[llength $args] < 1 || [llength $args] % 2 == 0} usage
    set w [lindex $args 0]
    set opts [lrange $args 1 end]
    foreach {o v} $opts {
        if {$o ni $options} {
            fail [list TCL LOOKUP INDEX option $o] "bad option \"$o\": must be [join [lrange $options 0 end-1] {, }], or [lindex $options end]"
        }
    }
    frame $w -class PdfView -borderwidth 0 -highlightthickness 0
    set c $w.canvas
    canvas $c -background #808080 -highlightthickness 0 -borderwidth 0 \
        -xscrollcommand [list ::ztk::priv::pdfview::scrolled $w x] \
        -yscrollcommand [list ::ztk::priv::pdfview::scrolled $w y] \
        -takefocus 1 -width 400 -height 500
    scrollbar $w.ys -orient vertical -command [list $c yview]
    scrollbar $w.xs -orient horizontal -command [list $c xview]
    grid $c -row 0 -column 0 -sticky nsew
    grid $w.ys -row 0 -column 1 -sticky ns
    grid $w.xs -row 1 -column 0 -sticky ew
    grid rowconfigure $w 0 -weight 1
    grid columnconfigure $w 0 -weight 1
    set views($w) [dict create document "" zoom fitwidth gap 10 scale 1 \
        pages {} tops {} built {} id [incr serial] pagecommand "" current 0 \
        background #808080 width 400 height 500 later "" laidw 0]
    rename ::$w ::ztk::priv::pdfview::frame$w
    proc ::$w {args} "::ztk::priv::pdfview::cmd [list $w] \$args"
    bind $c <Configure> [list ::ztk::priv::pdfview::resized $w]
    bind $c <ButtonPress-1> [list focus $c]
    bind $c <Up> [list ::ztk::priv::pdfview::scroll $w -1 units]
    bind $c <Down> [list ::ztk::priv::pdfview::scroll $w 1 units]
    bind $c <Left> [list $c xview scroll -1 units]
    bind $c <Right> [list $c xview scroll 1 units]
    bind $c <Prior> [list ::ztk::priv::pdfview::scroll $w -1 pages]
    bind $c <Next> [list ::ztk::priv::pdfview::scroll $w 1 pages]
    bind $c <Home> [list ::ztk::priv::pdfview::cmd $w {page 1}]
    bind $c <End> [list ::ztk::priv::pdfview::last $w]
    foreach k {<Control-plus> <Control-equal> <Control-KP_Add>} {
        bind $c $k [list ::ztk::priv::pdfview::step $w 1.25]
    }
    foreach k {<Control-minus> <Control-KP_Subtract>} {
        bind $c $k [list ::ztk::priv::pdfview::step $w 0.8]
    }
    bind $c <MouseWheel> [list ::ztk::priv::pdfview::wheel $w %D]
    bind $c <Button-4> [list ::ztk::priv::pdfview::scroll $w -3 units]
    bind $c <Button-5> [list ::ztk::priv::pdfview::scroll $w 3 units]
    bind $w <Destroy> [list ::ztk::priv::pdfview::destroyed $w %W]
    if {[catch {configure $w $opts} msg opt]} {
        destroy $w
        return -options $opt $msg
    }
    return $w
}

proc ::ztk::priv::pdfview::cmd {w words} {
    variable views
    set sub [lindex $words 0]
    set rest [lrange $words 1 end]
    switch -- $sub {
        configure {
            if {[llength $rest] == 0} {
                set out {}
                foreach o $::ztk::priv::pdfview::options { lappend out [list $o [cget $w $o]] }
                return $out
            }
            if {[llength $rest] == 1} { return [list [lindex $rest 0] [cget $w [lindex $rest 0]]] }
            if {[llength $rest] % 2} { fail {TCL WRONGARGS} "value for \"[lindex $rest end]\" missing" }
            configure $w $rest
            return
        }
        cget {
            if {[llength $rest] != 1} { fail {TCL WRONGARGS} "wrong # args: should be \"$w cget option\"" }
            return [cget $w [lindex $rest 0]]
        }
        page {
            if {[llength $rest] == 0} { return [dict get $views($w) current] }
            if {[llength $rest] != 1} { fail {TCL WRONGARGS} "wrong # args: should be \"$w page ?number?\"" }
            return [goto $w [lindex $rest 0]]
        }
        pages { return [llength [dict get $views($w) pages]] }
        scale { return [dict get $views($w) scale] }
        built {
            set out {}
            foreach {n _} [dict get $views($w) built] { lappend out $n }
            return [lsort -integer $out]
        }
        yview - xview {
            set r [$w.canvas $sub {*}$rest]
            if {[llength $rest]} { show $w }
            return $r
        }
        default {
            fail [list TCL LOOKUP SUBCOMMAND $sub] "bad option \"$sub\": must be built, cget, configure, page, pages, scale, xview, or yview"
        }
    }
}

proc ::ztk::priv::pdfview::cget {w o} {
    variable views
    switch -- $o {
        -document { return [dict get $views($w) document] }
        -zoom { return [dict get $views($w) zoom] }
        -gap { return [dict get $views($w) gap] }
        -background { return [dict get $views($w) background] }
        -width { return [dict get $views($w) width] }
        -height { return [dict get $views($w) height] }
        -pagecommand { return [dict get $views($w) pagecommand] }
    }
    variable options
    fail [list TCL LOOKUP INDEX option $o] "bad option \"$o\": must be [join [lrange $options 0 end-1] {, }], or [lindex $options end]"
}

proc ::ztk::priv::pdfview::configure {w opts} {
    variable views
    variable options
    set relayout 0
    foreach {o v} $opts {
        switch -- $o {
            -document {
                if {$v ne "" && [catch {ztcl::pdf pages $v}]} {
                    fail {ZTK PDFVIEW DOCUMENT} "can not find document \"$v\""
                }
                dict set views($w) document $v
                set relayout 1
            }
            -zoom {
                if {$v ni {fitwidth fitpage} && !([string is double -strict $v] && $v >= 10 && $v <= 6400)} {
                    fail {ZTK PDFVIEW ZOOM} "bad zoom \"$v\": must be fitwidth, fitpage, or a percent from 10 to 6400"
                }
                dict set views($w) zoom $v
                set relayout 1
            }
            -gap {
                if {![string is integer -strict $v] || $v < 0 || $v > 1000} {
                    fail {ZTK PDFVIEW GAP} "bad gap \"$v\": must be a count of pixels from 0 to 1000"
                }
                dict set views($w) gap $v
                set relayout 1
            }
            -background {
                $w.canvas configure -background $v
                dict set views($w) background $v
            }
            -width - -height {
                $w.canvas configure $o $v
                dict set views($w) [string range $o 1 end] [$w.canvas cget $o]
            }
            -pagecommand { dict set views($w) pagecommand $v }
            default {
                fail [list TCL LOOKUP INDEX option $o] "bad option \"$o\": must be [join [lrange $options 0 end-1] {, }], or [lindex $options end]"
            }
        }
    }
    if {$relayout} {
        if {[dict get $views($w) document] ne "" && [dict get $views($w) pages] eq "" || [lsearch -exact $opts -document] >= 0} {
            sizes $w
        }
        layout $w
    }
}

# The size of each page in points, from its crop box.
proc ::ztk::priv::pdfview::sizes {w} {
    variable views
    set d [dict get $views($w) document]
    set pages {}
    if {$d ne ""} {
        set n [ztcl::pdf pages $d]
        for {set i 1} {$i <= $n} {incr i} {
            set info [ztcl::pdf pageinfo $d $i]
            lassign [dict get $info cropbox] x0 y0 x1 y1
            lappend pages [list [expr {abs($x1 - $x0)}] [expr {abs($y1 - $y0)}]]
        }
    }
    dict set views($w) pages $pages
}

# The pixels of a point at the zoom, for the size of the canvas.
proc ::ztk::priv::pdfview::scaleOf {w} {
    variable views
    set v $views($w)
    set zoom [dict get $v zoom]
    if {[string is double -strict $zoom]} { return [expr {$zoom / 100.0}] }
    set gap [dict get $v gap]
    set cw [winfo width $w.canvas]
    set ch [winfo height $w.canvas]
    if {$cw <= 1} { set cw [$w.canvas cget -width] }
    if {$ch <= 1} { set ch [$w.canvas cget -height] }
    set pw 1
    set ph 1
    foreach p [dict get $v pages] {
        lassign $p a b
        if {$a > $pw} { set pw $a }
        if {$b > $ph} { set ph $b }
    }
    set s [expr {double($cw - 2 * $gap) / $pw}]
    if {$zoom eq "fitpage"} { set s [expr {min($s, double($ch - 2 * $gap) / $ph)}] }
    return [expr {max(0.05, min(64.0, $s))}]
}

proc ::ztk::priv::pdfview::layout {w} {
    variable views
    set c $w.canvas
    set keep [current $w]
    forget $w
    $c delete all
    set scale [scaleOf $w]
    dict set views($w) scale $scale
    set gap [dict get $views($w) gap]
    set y $gap
    set tops {}
    set wide 0
    foreach p [dict get $views($w) pages] {
        lassign $p pw ph
        set pw [expr {round($pw * $scale)}]
        set ph [expr {round($ph * $scale)}]
        if {$pw > $wide} { set wide $pw }
        lappend tops [list $y $pw $ph]
        incr y [expr {$ph + $gap}]
    }
    set cw [expr {max($wide + 2 * $gap, [winfo width $c])}]
    set n 0
    foreach t $tops {
        incr n
        lassign $t top pw ph
        set x [expr {($cw - $pw) / 2}]
        $c create rectangle $x $top [expr {$x + $pw}] [expr {$top + $ph}] -fill white -outline #606060 -tags [list page p$n]
    }
    dict set views($w) tops $tops
    dict set views($w) laidw [winfo width $c]
    $c configure -scrollregion [list 0 0 $cw $y]
    if {$keep > 0} { goto $w $keep } else { show $w }
}

# Deletes the pictures of the pages.
proc ::ztk::priv::pdfview::forget {w} {
    variable views
    foreach {n name} [dict get $views($w) built] { catch {ztk::draw delete $name} }
    dict set views($w) built {}
}

proc ::ztk::priv::pdfview::destroyed {w win} {
    variable views
    if {$win ne $w || ![info exists views($w)]} return
    forget $w
    after cancel [dict get $views($w) later]
    unset views($w)
    catch {rename ::$w {}}
}

proc ::ztk::priv::pdfview::scrolled {w axis first last} {
    variable views
    if {$axis eq "y"} {
        $w.ys set $first $last
        # The view moved: build the pages in view after the scroll.
        if {[info exists views($w)] && [dict get $views($w) later] eq ""} {
            dict set views($w) later [after idle [list ::ztk::priv::pdfview::later $w]]
        }
    } else {
        $w.xs set $first $last
    }
}

proc ::ztk::priv::pdfview::later {w} {
    variable views
    if {![info exists views($w)]} return
    dict set views($w) later ""
    show $w
}

proc ::ztk::priv::pdfview::resized {w} {
    variable views
    if {![info exists views($w)]} return
    # A new width centers the pages again, and a fit zoom follows the
    # size of the canvas.
    set zoom [dict get $views($w) zoom]
    if {[winfo width $w.canvas] != [dict get $views($w) laidw] ||
        ($zoom in {fitwidth fitpage} && abs([scaleOf $w] - [dict get $views($w) scale]) > 1e-3)} {
        layout $w
        return
    }
    show $w
}

# The rows in view of the canvas: the top and the bottom.
proc ::ztk::priv::pdfview::span {w} {
    set c $w.canvas
    set h [winfo height $c]
    if {$h <= 1} { set h [$c cget -height] }
    set top [$c canvasy 0]
    return [list $top [expr {$top + $h}]]
}

# Builds the picture of each page in view, and gives the current page
# its value.
proc ::ztk::priv::pdfview::show {w} {
    variable views
    set v $views($w)
    set d [dict get $v document]
    if {$d eq ""} return
    lassign [span $w] top bottom
    set c $w.canvas
    set scale [dict get $v scale]
    set built [dict get $v built]
    set n 0
    foreach t [dict get $v tops] {
        incr n
        lassign $t y pw ph
        if {$y >= $bottom || $y + $ph <= $top} continue
        if {[dict exists $built $n]} continue
        set name ::ztk::priv::pdfview::pic[dict get $v id]-$n
        ztk::draw create $name
        ztk::draw pdfpage $name $d $n -scale $scale
        lassign [$c coords p$n] x
        $c create picture $x $y -picture $name -tags [list picture q$n]
        dict set built $n $name
    }
    dict set views($w) built $built
    set cur [current $w]
    if {$cur != [dict get $views($w) current]} {
        dict set views($w) current $cur
        set cb [dict get $views($w) pagecommand]
        if {$cb ne ""} { uplevel #0 [list {*}$cb $cur] }
    }
}

# The page at the middle of the view, or 0 with no page.
proc ::ztk::priv::pdfview::current {w} {
    variable views
    set tops [dict get $views($w) tops]
    if {$tops eq ""} { return 0 }
    lassign [span $w] top bottom
    set mid [expr {($top + $bottom) / 2.0}]
    set n 0
    set best 1
    foreach t $tops {
        incr n
        lassign $t y pw ph
        if {$y <= $mid} { set best $n }
    }
    return $best
}

proc ::ztk::priv::pdfview::goto {w n} {
    variable views
    set count [llength [dict get $views($w) tops]]
    if {![string is integer -strict $n] || $n < 1 || $n > $count} {
        fail {ZTK PDFVIEW PAGE} "bad page \"$n\": must be from 1 to $count"
    }
    lassign [lindex [dict get $views($w) tops] [expr {$n - 1}]] y
    set c $w.canvas
    lassign [$c cget -scrollregion] _ _ _ total
    if {$total > 0} {
        $c yview moveto [expr {double($y - [dict get $views($w) gap]) / $total}]
    }
    show $w
    return $n
}

proc ::ztk::priv::pdfview::last {w} {
    variable views
    set n [llength [dict get $views($w) tops]]
    if {$n > 0} { goto $w $n }
    $w.canvas yview moveto 1
    show $w
}

proc ::ztk::priv::pdfview::scroll {w n what} {
    $w.canvas yview scroll $n $what
    show $w
}

proc ::ztk::priv::pdfview::wheel {w delta} {
    scroll $w [expr {$delta > 0 ? -3 : 3}] units
}

# Zooms by a factor, from the scale in use.
proc ::ztk::priv::pdfview::step {w k} {
    variable views
    set pct [expr {[dict get $views($w) scale] * 100 * $k}]
    set pct [expr {max(10, min(6400, round($pct)))}]
    configure $w [list -zoom $pct]
}
