# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The scroll of a Chromium view (ztk#1957): a notch of a mouse wheel moves
# the page 100 pixels, as Chrome does, and a trackpad moves it 1 pixel for
# each pixel of the fingers. Run it with the Chromium package:
#   ztk --headless --clock real --allow chromium tests/webview/chromium-scroll.tcl
ztk::webview .w -engine chromium -width 300 -height 200
pack .w
bind .w <<WebviewLoaded>> {set ::ok 1}
.w html {<body style="margin:0;height:5000px">tall</body>}
after 15000 {set ::ok 0}
vwait ::ok
proc wait {ms} {after $ms {set ::w 1}; vwait ::w}
wait 800
event generate .w <Motion> -x 50 -y 50
event generate .w <MouseWheel> -delta -120 -x 50 -y 50
wait 600
set notch [.w eval {window.scrollY}]
.w eval {window.scrollTo(0,0)}
wait 300
for {set i 0} {$i < 10} {incr i} {event generate .w <TouchpadScroll> -delta [expr {(0 << 16) | ((-7) & 0xffff)}] -x 50 -y 50}
wait 600
set pad [.w eval {window.scrollY}]
puts "wheel notch $notch, touchpad 10x7 $pad"
exit [expr {$notch == 100 && $pad == 70 ? 0 : 1}]
