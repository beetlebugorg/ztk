frame .f -width 80 -height 60; label .f.l -text hi; pack .f.l
wm manage .f
bind .f <Configure> {puts cfg; bind .f <Configure> {}; wm forget .f; foreach i {1 2 3 4 5 6 7 8} {label .l$i -text [string repeat Z 200]}}
update
puts [winfo exists .f],[winfo toplevel .f]
after 100; update; puts alive
