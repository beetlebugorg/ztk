frame .c; pack .c; update
bind .c <Unmap> {wm manage .c}
wm manage .c; update
puts [wm stackorder .]
destroy .c
puts [wm stackorder .]
