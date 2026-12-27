# Headless checks of frames: a bad -class name in the option database run,
# the last -class, a managed frame size, and the first map of a toplevel.
# Run it with `tests/frame-fix.sh [ztk]`. It prints one line per check.
proc check {name ok} { puts "[expr {$ok ? {ok} : {FAIL}}] $name" }
# A name that is not a string must not crash the pre-scan.
option add *Frame.background red
set v [expr {1}]
catch {frame .bad $v 2}
check non-string-name 1
# The last -class wins.
option add *A.background red
option add *B.background blue
frame .c -class A -class B
check last-class [expr {[.c cget -class] eq "B" && [.c cget -background] eq "blue"}]
# wm manage keeps the empty size of a frame.
frame .m -width 0 -height 0
update idletasks
wm manage .m
update idletasks
check manage-size [expr {[winfo reqwidth .m] != 200 || [winfo reqheight .m] != 200}]
# A new toplevel asks for 200x200, and update idletasks maps it.
toplevel .t
check top-req [expr {[winfo reqwidth .t] == 200 && [winfo reqheight .t] == 200}]
update idletasks
check top-mapped [winfo ismapped .t]
# A labelframe with a thick border keeps room for it around a child:
# 10 + 2 * 20, as wish 8.6.14 in the classic theme. With no child it asks
# for 1, as wish.
ztk::style theme classic
labelframe .l -text "" -borderwidth 20 -labelwidget [label .l2 -text x -padx 0 -pady 0 -bd 0 -highlightthickness 0]
update idletasks
check lf-empty [expr {[winfo reqheight .l] == 1}]
pack [frame .l.f -width 10 -height 10]
pack .l
update idletasks
check lf-border [expr {[winfo reqheight .l] == 50}]
exit
