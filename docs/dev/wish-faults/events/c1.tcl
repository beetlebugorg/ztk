proc bgerror m {puts "BG $m"}
wm geometry . 200x200+20+30
frame .a -width 60 -height 60; place .a -x 10 -y 5; frame .b -width 5 -height 5; place .b -x 100 -y 100; update; focus -force .a; update
proc P s {puts "   $s"}
foreach e {Key Button ButtonRelease Motion Enter Leave MouseWheel <U> Configure Expose FocusIn Map Property KeyRelease} {bind .a <$e> {P "%T x%x y%y X%X Y%Y t%t s%s b%b d%d D%D w%w h%h k%k K%K A%A N%N m%m f%f o%o E%E W%W a%a B%B"}}
foreach c {
 {<Key-a>} {<Key-a> -x 3 -y 4} {<Key-a> -rootx 3 -rooty 4} {<Key-a> -x 3 -y 4 -rootx 50 -rooty 60} {<Key-a> -time 77 -serial 5}
 {<Button-1>} {<Button-1> -x 3 -y 4} {<Button-1> -x 3} {<Button-1> -rootx 40 -rooty 50} {<Button-1> -rootx 40 -x 2} {<ButtonRelease-1> -x 7 -y 8}
 {<Motion> -x 5 -y 6} {<Motion>} {<Motion> -warp 0 -x 3 -y 3} {<Enter> -x 1 -y 1} {<Enter> -detail NotifyVirtual -focus 1 -mode NotifyGrab} {<Leave>}
 {<<U>>} {<<U>> -data {a b}} {<<U>> -x 4 -y 5} {<<U>> -x 4 -y 5 -state 1 -time 12 -data q} {<<U>> -detail foo}
 {<Button-2> -when tail} {<Button-1> -button 3} {<Key> -keysym b} {<Key> -keysym Return} {<Key-a> -keycode 38} {<Control-Shift-Key-c>}
 {<Shift-Button-1> -x 2 -y 2} {<B1-Motion> -x 2 -y 2 } {<Configure> -x 3 -y 4 -width 9 -height 8 -borderwidth 3} {<Expose> -x 1 -y 2 -width 9 -height 8 -count 3}
 {<FocusIn> -detail NotifyNonlinear} {<Property> -state NewValue} {<Map> -override 1} {<Double-Button-1>} {<Key-a><Key-b>} {<Foo>} {<Button-1> -data 3} {<Key-a> -sendevent 0} {<Button-1> -when foo}
 {<Button-1> -root .b -rootx 5} {<Motion> -x 5c -y 3} {<Motion> -x foo} {<Motion> -state 0x101} {<Button-1> -state foo} {<Enter> -mode foo} {<Key-a> -subwindow .b} {<Key-A>} {<Key-exclam>} {<Key-eacute>} {<Key-1>} {<1>} {<Button-6>} {<Button-1> -x 2 -y} {a} {ab} {}
 } { puts "$c"; if {[catch {event generate .a {*}$c} r]} {puts "  ERR $r"}; update }
puts "== bgerror order"
bind .a <<E>> {error one}
event generate .a <<E>>; puts after-gen; update; puts after-update
bind .a <Destroy> {error two}; bind .b <Destroy> {puts dest-b}
destroy .a .b; puts after-destroy; update
exit
