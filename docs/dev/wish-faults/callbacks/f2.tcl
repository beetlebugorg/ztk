frame .f -width 80 -height 60; button .f.l -text hi; pack .f.l
wm manage .f; update
bind .f.l <ButtonPress-1> {puts p; wm forget .f}
bind .f <Map> {puts map; wm forget .f}
bind .f.l <Enter> {puts enter; wm forget .f}
event generate .f.l <Enter>; update
wm manage .f; update; puts [winfo toplevel .f.l]
wm manage .f; bind .f <Map> {}; update; bind .f <Unmap> {puts unmap; wm forget .f}
wm withdraw .f; update; puts [winfo toplevel .f.l]
wm manage .f; update; bind .f <Unmap> {puts unmap; destroy .f}; wm iconify .f; update; puts alive
toplevel .t; update; bind .t <Unmap> {destroy .t}; wm withdraw .t; update
toplevel .t; bind .t <Map> {destroy .t}; puts [catch {tkwait visibility .t} r]:$r
toplevel .t; bind .t <Configure> {destroy .t}; wm geometry .t 300x300; update
toplevel .t; update; bind .t <Unmap> {destroy .t}; wm state .t iconic;update
toplevel .t; update; bind .t <FocusIn> {destroy .t}; focus -force .t;update
puts end
