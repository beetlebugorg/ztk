# The scene of ztk#1298 on --direct, panned by a finger of ztk::inject.
# The finger moves by 6 pixels every 16 ms, 100 moves up and 100 down,
# 600 moves in all, and the window closes. Run it with ZTK_FRAME_STATS=1:
# the lines input to draw and input to vblank give the time from each move
# to its frame (docs/dev/direct-gpu.md).
set W [winfo screenwidth .]; set H [winfo screenheight .]
wm geometry . ${W}x$H
canvas .c -yscrollincrement 1 -highlightthickness 0
pack .c -fill both -expand 1
frame .c.f
for {set i 0} {$i < 300} {incr i} {
    frame .c.f.r$i
    label .c.f.r$i.a -text "Row $i"
    label .c.f.r$i.b -text "Some detail text for row $i"
    button .c.f.r$i.c -text Open
    pack .c.f.r$i.a .c.f.r$i.b -side left -padx 4
    pack .c.f.r$i.c -side right -padx 4
    pack .c.f.r$i -fill x -pady 2
}
update
.c create window 0 0 -window .c.f -anchor nw -width $W
update
.c configure -scrollregion [.c bbox all]
set x [expr {$W / 2}]; set y [expr {$H - 100}]; set n 0; set dy -6
proc step {} {
    global x y n dy H
    if {$n == 0} {ztk::inject . touch down 0 $x $y}
    incr y $dy
    ztk::inject . touch move 0 $x $y
    incr n
    if {$n % 100 == 0} {set dy [expr {-$dy}]}
    if {$n >= 600} {ztk::inject . touch up 0 $x $y; destroy .; return}
    after 16 step
}
after 500 step
