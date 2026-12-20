# The parts of the canvas of Tk 9 only: `rotate`, the subcommand
# `image`, and the arc option `-height`. The output is of wish 9.1.0
# (tests/canvas-diff.sh runs a probe tk9* with `--tcl 9.1`). Each line
# is a name and the result, or the message of the error.
canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0
pack .c
update
proc t {name script} {
    if {[catch {uplevel 1 $script} r]} { set r "error: $r" }
    puts "$name: $r"
}
proc r2 {l} { lmap v $l {format %.2f $v} }
set l [.c create line 10 10 50 10 -tags line]
set r [.c create rectangle 10 10 50 30 -tags box]
set p [.c create polygon 10 60 40 60 25 90 -tags tri]
set x [.c create text 100 50 -text hi -tags word]
t rotate-line {.c rotate $l 10 10 90; r2 [.c coords $l]}
t rotate-back {.c rotate $l 10 10 -90; r2 [.c coords $l]}
t rotate-tri {.c rotate tri 25 70 180; r2 [.c coords tri]}
t rotate-text {.c rotate word 0 0 90; r2 [.c coords word]}
t rotate-rect {.c rotate box 30 20 45; r2 [.c coords box]}
t rotate-few {.c rotate $l 0 0}
t rotate-bad {.c rotate $l 0 0 x}
t rotate-badx {.c rotate $l x 0 10}
t rotate-none {.c rotate nothere 0 0 10}
t image-few {.c image}
# Tk 9.1 gives an empty message here; ztk names the image (docs/differences.md).
t image-bad {catch {.c image nosuch}}
image create photo pic -width 4 -height 3
t image-wh {.c image pic; list [image width pic] [image height pic]}
t image-sub {.c image pic 0}
t arc-height {.c create arc 100 200 300 200 -height [expr {(1-0.5*sqrt(3))*200}] -style arc -tags a4; .c bbox a4}
t arc-height-coords {r2 [.c coords a4]}
t arc-height-start {list [format %.6f [.c itemcget a4 -start]] [format %.6f [.c itemcget a4 -extent]] [.c itemcget a4 -height]}
t arc-height-neg {.c create arc 100 200 300 200 -height -20 -style arc -tags a5; list [r2 [.c coords a5]] [format %.2f [.c itemcget a5 -start]] [format %.2f [.c itemcget a5 -extent]]}
t arc-height-major {.c create arc 0 0 100 0 -height 80 -style chord -tags a6; list [r2 [.c coords a6]] [format %.2f [.c itemcget a6 -start]] [format %.2f [.c itemcget a6 -extent]]}
t arc-height-small {.c create arc 0 100 0 100 -height 100 -style arc -outline "" -tags a1; list [.c bbox a1] [.c coords a1] [.c itemcget a1 -start] [.c itemcget a1 -extent] [.c itemcget a1 -height]}
t arc-height-config {.c create arc 0 0 100 100 -start 0 -extent 90 -tags a7; .c itemconfigure a7 -height 10; list [r2 [.c coords a7]] [format %.2f [.c itemcget a7 -start]] [format %.2f [.c itemcget a7 -extent]]}
t arc-height-bad {.c create arc 0 0 10 10 -height x}
t arc-height-cfg {lrange [.c itemconfigure a7 -height] 0 end}
t arc-height-prefix {.c itemcget a7 -he}
exit
