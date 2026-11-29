# The app of tests/android-touch.sh: a canvas that fills the window, a
# target rectangle at a known place, and a log of the coordinates that
# the pointer bindings and the events of each finger get. A step of the
# test sets the zoom and the orientation, then the test taps and drags
# on the target in pixels of the screen.
canvas .c -highlightthickness 0 -background #20242c
pack .c -fill both -expand 1
proc target {} {
    .c delete all
    set w [winfo width .c]
    set h [winfo height .c]
    # The target: a square of a fifth of the short side, at 30 percent of
    # the width and 60 percent of the height.
    set s [expr {min($w, $h) / 5}]
    set x [expr {int($w * 0.3)}]
    set y [expr {int($h * 0.6)}]
    .c create rectangle $x $y [expr {$x + $s}] [expr {$y + $s}] -fill #4a8ad8 -outline ""
    puts "touch-test: target [wm attributes . -zoom] [winfo width .] [winfo height .] $x $y $s"
}
foreach {ev name} {<ButtonPress-1> press <B1-Motion> motion <ButtonRelease-1> release} {
    bind .c $ev [list apply {{name x y} {puts "touch-test: $name $x $y"}} $name %x %y]
}
foreach e {TouchBegan TouchMoved TouchEnded} {
    bind .c <<$e>> [list apply {{e d x y} {puts "touch-test: $e $d $x $y"}} $e %d %x %y]
}
bind .c <Configure> {after 0 target}
# The steps of the test: tk_step N from the test through a key.
set ::step 0
bind . <KeyPress-n> {
    incr ::step
    switch $::step {
        1 {wm attributes . -orientation landscape; wm attributes . -zoom 1.5}
        2 {wm attributes . -orientation portrait; wm attributes . -zoom 1.0}
    }
    after 300 target
}
focus -force .
# The folder of `tk appdata` takes a write and a read.
if {![catch {
    set f [open "[tk appdata]/touch-test.txt" w]
    puts -nonewline $f saved
    close $f
    set f [open "[tk appdata]/touch-test.txt"]
    set back [read $f]
    close $f
} err]} {puts "touch-test: appdata $back"} else {puts "touch-test: appdata error $err"}
