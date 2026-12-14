# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The background of a page with the Chromium engine (ztk#2384): a page
# with no background shows white, as in Chrome, when the theme gives the
# widget a transparent background, and a page with its own background
# shows it. The test reads a pixel of the page in `ztk::snapshot`.
# Run it with the Chromium package:
#   ztk --headless --clock real --allow chromium tests/webview/chromium-background.tcl
set pass 0
set fail 0
proc check {what ok} {
    if {[uplevel 1 [list expr $ok]]} {incr ::pass} else {incr ::fail; puts "FAIL: $what"}
}
# The color of the pixel X, Y of the widget W, in the snapshot of the window.
proc pixel {w x y} {
    set img [image create photo -data [ztk::snapshot .]]
    set s [expr {double([image width $img]) / [winfo width .]}]
    set px [expr {int(([winfo rootx $w] - [winfo rootx .] + $x) * $s)}]
    set py [expr {int(([winfo rooty $w] - [winfo rooty .] + $y) * $s)}]
    set c [$img get $px $py]
    image delete $img
    return $c
}
proc show {html} {
    unset -nocomplain ::loaded
    .w html $html
    set id [after 15000 {set ::loaded 0}]
    vwait ::loaded
    after cancel $id
    after 500 {set ::t 1}; vwait ::t
}
ztk::webview .w -engine chromium -width 200 -height 120
pack .w
bind .w <<WebviewLoaded>> {set ::loaded 1}
show {<p>no background</p>}
check "a page with no background is white: [pixel .w 150 100]" {[pixel .w 150 100] eq {255 255 255}}
show {<body style="background: rgb(0, 128, 255)"><p>blue</p></body>}
check "a page with its own background shows it: [pixel .w 150 100]" {[pixel .w 150 100] eq {0 128 255}}
destroy .w
puts "engine: chromium"
puts "webview background: $pass pass, $fail fail"
exit
