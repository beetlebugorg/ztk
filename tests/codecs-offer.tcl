# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# ztk::webview::offerCodecs (src/library/get.tcl, ztk#1900) on the
# headless backend: a "no" asks once, a second event asks no more, and a
# "yes" with no grant shows the error of the download.
#   ztk --headless --clock real tests/codecs-offer.tcl
set pass 0
set fail 0
proc check {what ok} {
    if {[uplevel 1 [list expr $ok]]} {incr ::pass} else {incr ::fail; puts "FAIL: $what"}
}
ztk::inject . dialog no
check "a no" {[ztk::webview::offerCodecs . video/mp4] eq "asked"}
check "it asks once" {[ztk::webview::offerCodecs . video/mp4] eq "skipped"}
check "no window" {![winfo exists .__ztk_codecs]}
set ::ztk::priv::codecs::asked {}
# A yes: the download needs the grant chromium, so it fails, and the
# error shows in a dialog.
rename tk_messageBox real_messageBox
proc tk_messageBox {args} {lappend ::boxes [dict get $args -message]; return [real_messageBox {*}$args]}
ztk::inject . dialog yes
check "a yes" {[ztk::webview::offerCodecs . audio/aac] eq "asked"}
set id [after 3000 {set ::boxes timeout}]
ztk::inject . dialog ok
vwait ::boxes
after cancel $id
after 300 {set ::t 1}; vwait ::t
check "the error shows: $::boxes" {[lindex $::boxes end] eq "The download failed."}
check "the progress window is gone" {![winfo exists .__ztk_codecs]}
# offerEngine: a view of the system engine with no reason is installed.
ztk::webview .s
check "no offer with no reason: [.s engine -reason]" {[ztk::webview::offerEngine .s] eq "installed"}
destroy .s
puts "codecs offer: $pass pass, $fail fail"
exit
