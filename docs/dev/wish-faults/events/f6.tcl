frame .m; frame .m.a -width 10 -height 10; frame .m.b
place .m.a -x 5; pack .m.b; pack .m; bind .m.a <Map> {puts "f6 Map"}; bind .m.a <Unmap> {puts "f6 Unmap"}
.m configure -width 50 -height 50; update; pack forget .m; update; puts "f6 ismapped [winfo ismapped .m.a]"; pack .m; update
toplevel .t; pack [frame .t.f -width 9 -height 9]; update; bind .t.f <Map> {puts "f6 t Map"}; bind .t.f <Unmap> {puts "f6 t Unmap"}
wm withdraw .t; update; wm deiconify .t; update
exit
