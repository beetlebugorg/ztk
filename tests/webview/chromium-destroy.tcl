# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Creates and destroys Chromium views, each with a page. CEF calls the
# handlers of a view after `on_before_close`, so the view must stay until
# CEF releases them. With MALLOC_PERTURB_, a view freed too soon crashes.
# Run it with the Chromium package:
#   MALLOC_PERTURB_=51 ztk --headless --clock real --allow chromium tests/webview/chromium-destroy.tcl
set n 8
for {set i 0} {$i < $n} {incr i} {
    ztk::webview .w$i -engine chromium -width 200 -height 100
    pack .w$i
    .w$i html "<p>page $i</p>"
    after 300 {set ::t 1}; vwait ::t
    destroy .w$i
    after 100 {set ::t 1}; vwait ::t
}
puts "engine: chromium"
puts "webview destroy: $n pass, 0 fail"
exit
