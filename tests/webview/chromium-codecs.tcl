# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# <<WebviewCodecs>> with the Chromium engine (ztk#1900): a page asks for
# H.264 or AAC, which the package chromium does not play, and the widget
# gives the type once for each page. With the package chromium-codecs
# the types play, and no event comes.
# Run it with the Chromium package:
#   ztk --headless --clock real --allow chromium tests/webview/chromium-codecs.tcl
set pass 0
set fail 0
proc check {what ok} {
    if {[uplevel 1 [list expr $ok]]} {incr ::pass} else {incr ::fail; puts "FAIL: $what"}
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
set types {}
bind .w <<WebviewCodecs>> {lappend ::types %d}
set codecs [string match "* codecs" [.w engine]]
set h264 {video/mp4; codecs="avc1.42E01E"}
show {<p>media</p>}
set answer [.w eval "document.createElement('video').canPlayType('$h264')"]
.w eval "document.createElement('video').canPlayType('$h264')"
.w eval {document.createElement('video').canPlayType('video/webm; codecs="vp9"')}
after 300 {set ::t 1}; vwait ::t
if {$codecs} {
    check "the package with codecs plays H.264: $answer" {$answer ne ""}
    check "no event with the codecs: $types" {[llength $types] == 0}
} else {
    check "the plain package does not play H.264: $answer" {$answer eq ""}
    check "one event for H.264: $types" {$types eq [list $h264]}
}
# A <source> of H.264 in a page with no script.
set types {}
show {<video><source src="/clip.mp4" type='video/mp4; codecs="avc1.4D401E"'></video>}
if {$codecs} {
    check "no event for a source with the codecs: $types" {[llength $types] == 0}
} else {
    check "an event for a source of H.264: $types" {$types eq {{video/mp4; codecs="avc1.4D401E"}}}
}
# A missing file of a type that plays gives no event.
set types {}
show {<video src="/missing.webm"></video>}
check "no event for a missing file: $types" {[llength $types] == 0}
destroy .w
puts "engine: chromium"
puts "webview codecs: $pass pass, $fail fail"
exit
