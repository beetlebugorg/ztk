# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The check of ztk::webview::offerCodecs (ztk#1900) with a release on a
# local server (tests/get-download.sh): a release with this target shows
# the dialog, and a release with no entry for it shows nothing.
#   ZTK_PACKAGE_URL=URL ztk --headless --clock real --allow chromium,webview tests/codecs-offer-check.tcl CASE SPEC
# CASE is `found` or `missing`; SPEC is the package with the version.
set case [lindex $argv 0]
set ::ztk::priv::codecs::spec(chromium-codecs) [lindex $argv 1]
rename tk_messageBox real_messageBox
proc tk_messageBox {args} {lappend ::boxes [dict get $args -message]; return [real_messageBox {*}$args]}
ztk::inject . dialog no
puts "result [ztk::webview::offerCodecs . video/mp4]"
after 1500 {set ::t 1}; vwait ::t
puts "boxes [info exists ::boxes]"
if {[info exists ::boxes]} {puts "first [lindex $::boxes 0]"}
puts "again [ztk::webview::offerCodecs . video/mp4]"
exit
