# The parts of the canvas that are new in Tk 9: rotate, image, the arc
# option -height, and the defaults and messages that Tk 9 changed. The
# oracle is wish 9.1. Each line is a name and the result, or the message
# of the error.
canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0 -bg white
pack .c
update
proc t {name script} {
    if {[catch {uplevel 1 $script} r]} { set r "error: $r" }
    puts "$name: $r"
}
# Two decimals, and 0 for -0.
proc r2 {l} { lmap v $l { format %.2f [expr {abs($v) < 0.005 ? 0.0 : $v}] } }
t rotate-args {.c rotate}
t rotate-few {.c rotate all 0 0}
t rotate-bad-x {.c rotate all x 0 0}
t rotate-bad-y {.c rotate all 0 y 0}
t rotate-bad-angle {.c rotate all 0 0 z}
t rotate-none {.c rotate nothere 0 0 90}
t rotate-units {.c create line 10 0 20 0 -tags u; .c rotate u 30 0 90; r2 [.c coords u]}
set i 0
foreach {type coords} {
    arc {10 10 50 30} bitmap {30 20} line {10 10 50 30 40 60}
    oval {10 10 50 30} polygon {10 10 50 30 40 60} rectangle {10 10 50 30}
    text {30 20} image {30 20}
} {
    set opts {}
    if {$type eq "bitmap"} { set opts {-bitmap gray50} }
    if {$type eq "text"} { set opts {-text hi} }
    set id [.c create $type {*}$coords {*}$opts]
    t rotate-$type-90 {.c rotate $id 30 20 90; r2 [.c coords $id]}
    t rotate-$type-30 {.c rotate $id 0 0 30; r2 [.c coords $id]}
    t rotate-$type-neg {.c rotate $id 5 5 -45; r2 [.c coords $id]}
    .c delete $id
}
.c create rectangle 0 0 10 10 -tags {m}
.c create rectangle 20 0 30 10 -tags {m}
t rotate-many {.c rotate m 0 0 180; lmap i [.c find withtag m] { r2 [.c coords $i] }}
.c delete all
t image-args {.c image}
# Tk gives an empty message here, and ztk names the image.
t image-bad-photo {catch {.c image nophoto}}
image create photo p0
.c create rectangle 10 10 50 50 -fill red -outline {}
t image-size {.c image p0; list [image width p0] [image height p0]}
t image-pixel {lmap xy {{20 20} {5 5} {199 99}} { p0 get {*}$xy }}
image create photo p1
t image-sub {.c image p1 2; list [image width p1] [image height p1]}
image create photo p2
t image-sub-zoom {.c image p2 2 3; list [image width p2] [image height p2]}
t image-sub-bad {.c image p2 x}
foreach f {{3} {-1} {1 -2} {1 0} {300} {2 3}} {
    image create photo pf
    t "image-factor $f" {.c image pf {*}$f; list [image width pf] [image height pf]}
    image delete pf
}
t image-zoom-bad {.c image p2 1 0}
t image-sub-zero {.c image p2 0}
t image-extra {.c image p2 1 1 1}
.c configure -scrollregion {0 0 300 300}
image create photo p3
t image-scrollregion {.c image p3; list [image width p3] [image height p3]}
.c configure -scrollregion {}
t arc-height-get {.c create arc 10 10 90 10 -height 20 -tags h1; .c itemcget h1 -height}
t arc-height-coords {r2 [.c coords h1]}
t arc-height-start {list [format %.2f [.c itemcget h1 -start]] [format %.2f [.c itemcget h1 -extent]]}
t arc-height-neg {.c create arc 10 10 90 10 -height -20 -tags h2; list [r2 [.c coords h2]] [format %.2f [.c itemcget h2 -start]] [format %.2f [.c itemcget h2 -extent]]}
t arc-height-zero {.c create arc 10 10 90 90 -height 0 -start 10 -extent 30 -tags h3; list [r2 [.c coords h3]] [.c itemcget h3 -start] [.c itemcget h3 -extent]}
t arc-height-bad {.c create arc 10 10 90 10 -height x}
t arc-height-units {.c create arc 0 0 2c 0 -height 5m -tags h4; r2 [.c coords h4]}
t arc-height-config {.c itemconfigure h3 -height 10; list [r2 [.c coords h3]] [format %.2f [.c itemcget h3 -start]] [format %.2f [.c itemcget h3 -extent]]}
t poly-defaults {set p [.c create polygon 0 0 10 0 5 5]; list [.c itemcget $p -fill] [.c itemcget $p -outline]}
t text-underline {set x [.c create text 0 0 -text abc]; .c itemcget $x -underline}
t text-underline-end {.c itemconfigure $x -underline end; .c itemcget $x -underline}
t text-underline-endm {.c itemconfigure $x -underline end-1; .c itemcget $x -underline}
t text-underline-bad {.c itemconfigure $x -underline foo}
t text-underline-none {.c itemconfigure $x -underline {}; .c itemcget $x -underline}
t text-angle-get {.c itemconfigure $x -angle 370; .c itemcget $x -angle}
t text-angle-neg {.c itemconfigure $x -angle -30; .c itemcget $x -angle}
t text-width-neg {.c itemconfigure $x -width -5}
t line-width-bad {.c create line 0 0 1 1 -width x}
exit
