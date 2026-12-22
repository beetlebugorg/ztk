panedwindow .p; pack .p; frame .p.a -width 50 -height 50; frame .p.b -width 50 -height 50; .p add .p.a .p.b; update
bind .p.a <Unmap> {puts u; .p forget .p.b}; .p forget .p.a .p.b; update; puts <[.p panes]>
destroy .p
ttk::notebook .n; pack .n; frame .n.a; frame .n.b; frame .n.c; .n add .n.a -text a; .n add .n.b -text b; .n add .n.c -text c; update
bind .n.a <Unmap> {puts u2; destroy .n.b}; .n select .n.b; update; puts <[.n tabs]>
bind .n.c <Unmap> {puts u3; .n forget 0}; catch {.n select .n.a}; update; .n select .n.c; update; catch {.n forget .n.c}; update; puts <[.n tabs]>
puts end
