toplevel .t; update; bind .t <Unmap> {destroy .t}; wm withdraw .t; update
toplevel .t; bind .t <Map> {destroy .t}; puts [catch {tkwait visibility .t} r]:$r
toplevel .t; bind .t <Configure> {destroy .t}; wm geometry .t 300x300; update
toplevel .t; update; bind .t <Unmap> {destroy .t}; wm state .t iconic;update
toplevel .t; update; bind .t <FocusIn> {destroy .t}; focus -force .t;update
toplevel .t; button .t.b; pack .t.b; update; bind .t.b <Enter> {destroy .t}; event generate .t.b <Enter>; update
frame .f; button .f.b; pack .f.b; pack .f; update; bind .f.b <Unmap> {destroy .f}; puts [catch {wm manage .f} r]:$r; update
toplevel .t; update; bind .t <Unmap> {destroy .t}; puts [catch {wm forget .t} r]:$r; update
toplevel .t; wm protocol .t WM_DELETE_WINDOW {destroy .t}; update
rename tk_textCopy {}; proc p {} {}
puts end
