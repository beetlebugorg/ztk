# The limits of a window with the title bar that ztk draws, for
# tests/wayland-csd.sh. The window has `wm minsize . 300 200`. The test
# drags its bottom right corner toward the top left, and then again after
# `wm resizable . 0 0`. The script prints the size of the window after
# each drag, and the height of the bar on the line "start".
wm title . "ztk limits"
wm geometry . 480x300
wm minsize . 300 200
label .l -text "The content of the window"
place .l -x 0 -y 0
after 800 {puts "start [winfo width .] [winfo height .] [winfo y .l]"; flush stdout}
after 4000 {puts "min [winfo width .] [winfo height .]"; flush stdout; wm resizable . 0 0}
after 7000 {puts "fixed [winfo width .] [winfo height .]"; flush stdout; exit 0}
after 15000 {puts timeout; flush stdout; exit 1}
