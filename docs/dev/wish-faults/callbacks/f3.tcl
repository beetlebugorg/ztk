frame .f -width 80 -height 60
wm manage .f
bind .f <Map> {puts map; bind .f <Map> {}; wm forget .f}
update; puts [winfo exists .f],[winfo toplevel .f]
after 200 {puts alive; set x 1}; vwait x
