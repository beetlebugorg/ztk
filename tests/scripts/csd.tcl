# The title bar that ztk draws on a compositor with no server-side
# decorations. A label at the point 0,0 of the content shows the top of
# the content: the height of the drawn bar, or 0 with a frame of the
# compositor. The script prints that line, and "closed" when the close
# button of the bar closes the window. A second toplevel prints the top of
# its content on the line "second".
wm title . "ztk title bar"
wm geometry . 480x300
label .l -text "The content of the window"
place .l -x 0 -y 0
wm protocol . WM_DELETE_WINDOW {puts closed; flush stdout; exit 0}
toplevel .t
wm title .t "A second window"
label .t.l -text "The content of the second window"
place .t.l -x 0 -y 0
after 500 {puts "top [winfo y .l] width [winfo width .]"; puts "second [winfo y .t.l]"; flush stdout}
after 15000 {puts timeout; flush stdout; exit 1}
