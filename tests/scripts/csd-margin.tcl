# The margin of the surface around a window with the title bar that ztk
# draws, for tests/wayland-csd.sh. The window is floating: the test reads
# the pixels of the shadow in the margin. It then tiles the window, which
# has no margin on a tiled edge. The script prints the size of the window
# at the start and after the tile.
wm title . "ztk margin"
wm geometry . 400x250
. configure -background #3366cc
after 800 {puts "start [winfo width .] [winfo height .]"; flush stdout}
after 4000 {puts "tiled [winfo width .] [winfo height .]"; flush stdout; exit 0}
after 15000 {puts timeout; flush stdout; exit 1}
