frame .c; frame .c.k; pack .c.k; pack .c; update
bind .c.k <Unmap> {destroy .c}
puts [catch {wm manage .c} m]$m; update
puts [wm stackorder .]
toplevel .t; bind .t <Destroy> {catch {wm forget .t}; catch {wm manage .t}}; update; destroy .t; puts [wm stackorder .]
frame .d; pack .d; bind .d <Destroy> {catch {wm manage .d}}; update; destroy .d; puts [wm stackorder .]
toplevel .e; frame .e.k; pack .e.k; update; bind .e.k <Destroy> {catch {wm forget .e}; catch {wm manage .e}; catch {destroy .e}}; destroy .e; update; puts [wm stackorder .]
frame .g; frame .g.k; pack .g; bind .g.k <Destroy> {wm manage .g}; update; destroy .g; update;  puts [wm stackorder .]
