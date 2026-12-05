# The pixels of the drawing (ztk#853): each scene draws items on a white
# canvas, `.c image` (Tk 9) copies the canvas into a photo, and the probe
# prints the runs of colors along a row or a column. Each pixel gets the
# name of the nearest color of a short list, so that a pixel of an
# antialiased edge of ztk and an aliased pixel of Tk can give the same
# name. The scans cross the edges where they are straight, so that both
# programs fill whole pixels there. The oracle is wish 9.1 on X11.
canvas .c -width 120 -height 100 -highlightthickness 0 -bd 0 -bg white
pack .c
update
image create photo shot
image create photo ph -width 4 -height 4
ph put {{red red blue blue} {red red blue blue} {green green yellow yellow} {green green yellow yellow}}
set names {white {255 255 255} black {0 0 0} red {255 0 0} blue {0 0 255} green {0 128 0} yellow {255 255 0}}
proc name {rgb} {
    global names
    set best ?; set bd 1e9
    foreach {n c} $names {
        set d 0
        foreach a $rgb b $c { set d [expr {$d + ($a - $b) ** 2}] }
        if {$d < $bd} { set bd $d; set best $n }
    }
    # Half way between two colors is no name.
    if {$bd > 3 * 64 * 64} { return ? }
    return $best
}
# The runs of names from (x0,y0) to (x1,y1) along a row or a column.
proc runs {x0 y0 x1 y1} {
    set out {}; set prev {}; set start 0
    set n [expr {max($x1 - $x0, $y1 - $y0)}]
    for {set i 0} {$i <= $n} {incr i} {
        set x [expr {$x0 == $x1 ? $x0 : $x0 + $i}]
        set y [expr {$y0 == $y1 ? $y0 : $y0 + $i}]
        set c [name [shot get $x $y]]
        if {$c ne $prev} {
            if {$prev ne ""} { lappend out "$start-[expr {$i - 1}]:$prev" }
            set prev $c; set start $i
        }
    }
    lappend out "$start-$n:$prev"
    return $out
}
proc scene {name script scans} {
    .c delete all
    uplevel #0 $script
    update
    .c image shot
    foreach s $scans { puts "$name [lrange $s 0 3]: [runs {*}$s]" }
}
scene rect-w1 {.c create rectangle 20 20 80 60 -outline black -width 1} {{10 40 90 40} {50 10 50 70}}
scene rect-w1-fill {.c create rectangle 20 20 80 60 -outline black -width 1 -fill red} {{10 40 90 40} {50 10 50 70}}
scene rect-w2 {.c create rectangle 20 20 80 60 -outline black -width 2} {{10 40 90 40}}
scene rect-w3-fill {.c create rectangle 20 20 80 60 -outline black -width 3 -fill red} {{10 40 90 40}}
scene rect-nooutline {.c create rectangle 20 20 80 60 -outline {} -fill red} {{10 40 90 40}}
scene rect-frac {.c create rectangle 20.4 20.6 80.5 60.5 -outline black -fill red} {{10 40 90 40} {50 10 50 70}}
scene poly-square {.c create polygon 20 20 80 20 80 60 20 60 -fill red -outline black} {{10 40 90 40} {50 10 50 70}}
scene poly-square-w3 {.c create polygon 20 20 80 20 80 60 20 60 -fill red -outline black -width 3} {{10 40 90 40}}
scene poly-default {.c create polygon 20 20 80 20 80 60 20 60} {{10 40 90 40}}
scene oval-w1-fill {.c create oval 20 20 100 80 -outline black -width 1 -fill blue} {{10 50 110 50} {60 10 60 90}}
scene oval-w1 {.c create oval 20 20 100 80 -outline black -width 1} {{10 50 110 50} {60 10 60 90}}
scene oval-w3 {.c create oval 20 20 100 80 -outline black -width 3} {{10 50 110 50}}
scene circle-w1 {.c create oval 20 20 80 80 -outline black -fill red} {{10 50 90 50}}
scene arc-pieslice {.c create arc 20 20 100 80 -start 0 -extent 90 -style pieslice -fill red -outline black} {{55 10 55 60} {60 50 95 50}}
scene arc-chord {.c create arc 20 20 100 80 -start 90 -extent 180 -style chord -fill red -outline black} {{10 50 70 50}}
scene arc-arc {.c create arc 20 20 100 80 -start 180 -extent 180 -style arc -outline black -width 1} {{60 40 60 90}}
scene line-h1 {.c create line 20 30 100 30 -fill black} {{60 20 60 40} {10 30 110 30}}
scene line-h2 {.c create line 20 30 100 30 -fill black -width 2} {{60 20 60 40}}
scene line-h3 {.c create line 20 30 100 30 -fill black -width 3} {{60 20 60 40} {10 30 110 30}}
scene line-v1 {.c create line 30 20 30 90 -fill black} {{20 50 40 50} {30 10 30 95}}
scene line-cap {.c create line 20 30 100 30 -width 9 -capstyle projecting} {{10 30 110 30}}
scene line-round {.c create line 20 30 100 30 -width 9 -capstyle round} {{10 30 110 30}}
scene line-dash {.c create line 10 30 110 30 -dash {6 4}} {{5 30 115 30}}
scene line-arrow {.c create line 20 50 100 50 -arrow both -width 1} {{30 50 90 50} {24 40 24 60}}
scene bitmap {.c create bitmap 60 50 -bitmap gray50 -foreground blue -background yellow} {{50 50 70 50} {60 40 60 60}}
scene image {.c create image 60 50 -image ph} {{55 49 65 49} {55 51 65 51}}
scene stipple {.c create rectangle 20 20 80 60 -fill black -stipple gray50 -outline {}} {{15 40 35 40}}
scene rotate {.c create rectangle 20 20 80 60 -fill red -outline black -tags r; .c rotate r 50 40 90} {{10 40 90 40}}
exit
