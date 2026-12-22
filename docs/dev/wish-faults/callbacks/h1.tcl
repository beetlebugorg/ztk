# held command values reconfigured while they run
set c1 [list apply {{a b} {.b configure -command {}; set ::z [string repeat Q 40]; puts "$a $b"}} firstlongargument secondlongargument]
button .b; .b configure -command $c1; unset c1
.b invoke
toplevel .t
wm protocol .t WM_DELETE_WINDOW [list apply {{a b} {wm protocol .t WM_DELETE_WINDOW {}; set ::z [string repeat Q 40]; puts "$a $b"}} firstlongargument secondlongargument]
set x [wm protocol .t WM_DELETE_WINDOW]
wm protocol .t WM_DELETE_WINDOW {}
puts $x
menu .m -tearoff 0 -postcommand [list apply {{a b} {.m configure -postcommand {}; puts "$a $b"}} firstlongargument secondlongargument]
.m add command -label x -command [list apply {{a b} {.m delete 0 end; puts "$a $b"}} firstlongargument secondlongargument]
.m post 1 1; .m invoke 0
entry .e -validate key -vcmd [list apply {{a b} {.e configure -vcmd {}; puts "$a $b"; expr 1}} firstlongargument %P]
.e insert 0 abc
listbox .l -yscrollcommand [list apply {{a b args} {.l configure -yscrollcommand {}; puts "$a $b $args"}} firstlongargument secondlongargument]
pack .l; .l insert end a b; update
scale .s -command [list apply {{a b args} {.s configure -command {}; puts "$a $b $args"}} firstlongargument secondlongargument]
pack .s; update; .s set 5; update
spinbox .sp -from 0 -to 5 -command [list apply {{a b args} {.sp configure -command {}; puts "$a $b $args"}} firstlongargument %s]
.sp invoke buttonup
puts done
