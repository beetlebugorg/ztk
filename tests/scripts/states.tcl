# Window states on Wayland: `wm state . zoomed` maximizes the window,
# `wm state . normal` puts it back, and `wm state .` gives the state of
# the compositor. Each step waits up to 5 seconds for the state, and
# prints the state and the width.
wm title . "ztk states"
wm geometry . 300x200
pack [ttk::label .l -text "States" -padding 20]
proc wait_for {state then {n 0}} {
    if {[wm state .] ne $state && $n < 50} {
        after 100 [list wait_for $state $then [incr n]]
        return
    }
    after 1000 $then
}
after 800 {
    puts "before [wm state .] [winfo width .]"
    wm state . zoomed
    wait_for zoomed {
        puts "zoomed [wm state .] [wm attributes . -zoomed] [winfo width .]"
        wm state . normal
        wait_for normal {puts "normal [wm state .] [winfo width .]"; exit}
    }
}
