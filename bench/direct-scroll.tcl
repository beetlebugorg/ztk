# The scene of ztk#1298 for --direct: 300 rows of two labels and a button in
# a canvas window item, the size of the screen. The canvas scrolls by 6
# pixels every 16 ms, down and up, and the window closes. Run it with
# ZTK_FRAME_STATS=1 for the times of the frames (docs/dev/direct-gpu.md).
# The optional argument is the time in milliseconds (default 9600, 600
# steps). `ztk direct perf` runs it for a set time.
set run_ms 9600
if {[llength $argv] > 0} {set run_ms [lindex $argv 0]}
set steps [expr {int(($run_ms + 8) / 16)}]
if {$steps < 1} {set steps 1}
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
set n 0; set dir 6
proc step {} {
    global n dir steps
    .c yview scroll $dir units
    incr n
    if {$n % 150 == 0} {set dir [expr {-$dir}]}
    if {$n >= $steps} {destroy .; return}
    after 16 step
}
after 500 step
