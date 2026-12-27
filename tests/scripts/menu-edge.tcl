# Posts a menu near the edges of a window that fills the screen, and prints
# the menus that go over an edge. For tests/wayland-menu-edge.sh.
menu .m -tearoff 0
menu .m.c -tearoff 0
foreach x {"Zoom in" "Zoom out" "Show all the charts"} {.m.c add command -label $x}
.m add command -label "What is here at this place?"
.m add cascade -label Chart -menu .m.c
proc wait ms {after $ms {set ::waited 1}; vwait ::waited}
wait 300
if {[lindex $argv 0] eq "full"} {wm attributes . -fullscreen 1; wait 500}
puts "window [winfo width .]x[winfo height .]"
foreach {x y} {100 100 600 100 600 1200 20 1270} {
    tk_popup .m $x $y
    wait 200
    .m postcascade 1
    wait 200
    foreach m {.m .m.c} {
        set r [expr {[winfo rootx $m] + [winfo width $m]}]
        set b [expr {[winfo rooty $m] + [winfo height $m]}]
        if {![winfo ismapped $m] || [winfo rootx $m] < 0 || [winfo rooty $m] < 0 || $r > [winfo width .] || $b > [winfo height .]} {
            puts "$m of $x $y goes over an edge: $r $b"
        }
    }
    # With room, the menu stays at its point.
    if {$x == 100} {puts "at [winfo rootx .m]"}
    .m unpost
    wait 100
}
puts done
exit
