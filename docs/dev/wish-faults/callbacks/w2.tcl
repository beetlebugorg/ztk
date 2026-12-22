# -create gives a window whose Unmap/Map destroys things
text .t; pack .t
frame .t.f; pack [frame .g]; frame .g.x -width 9 -height 9
.t window create end -create {destroy .t; frame .zz} 
update; puts a
text .t; pack .t; .t window create end -create {.t delete 1.0 end; label .t.q -text q}
.t insert end xx; update; puts b
panedwindow .p; pack .p; frame .p.a -width 50 -height 50; frame .p.b -width 50 -height 50; .p add .p.a .p.b; update
bind .p.a <Unmap> {.p forget .p.b}; .p forget .p.a .p.b; puts [.p panes]; 
.p add .p.a .p.b; update; bind .p.a <Configure> {destroy .p.b}; .p configure -width 200; update; puts [.p panes]
ttk::notebook .n; pack .n; frame .n.a; frame .n.b; .n add .n.a -text a; .n add .n.b -text b; update
bind .n.a <Unmap> {destroy .n.b}; .n select .n.b; update; puts [.n tabs]
bind .n.a <Unmap> {.n forget .n.a}; catch {.n hide .n.a}; update;  puts [.n tabs]
puts end
