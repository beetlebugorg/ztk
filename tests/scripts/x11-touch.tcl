# The events of fingers in a window at 0 0, for tests/x11-touch.sh. The script
# ends when the file of its argument is there.
wm title . touch
wm geometry . 600x400+0+0
frame .f -background white
pack .f -fill both -expand 1
proc say {args} { puts $args; flush stdout }
foreach e {TouchBegan TouchMoved TouchEnded} { bind .f <<$e>> [list say $e %d %x %y] }
foreach e {PinchBegan PinchMoved PinchEnded} { bind .f <<$e>> [list say $e %d %x %y] }
bind .f <Button-1> {say press %x %y}
bind .f <ButtonRelease-1> {say release %x %y}
proc look {} {
    if {[file exists [lindex $::argv 0]]} exit
    after 50 look
}
look
after 200 {say ready [winfo rootx .f] [winfo rooty .f]}
