# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Tests that a live demo of the built docs site (docs/site/live.js) grows
# its window to the size that the content of its script requests, as a
# desktop window of ztk does (wm minsize, Q339), in a headless Chromium.
#
# URL is the root of the site, served over HTTP:
#
#     (cd FOLDER && python3 -m http.server 8123) &   # FOLDER has the site in ztk/
#     ztcl --allow file,channels,socket,package,clock,event,exec --tclsh tests/site-demo-fit.tcl http://127.0.0.1:8123/ztk/
#
# The exit code is 0 when the test passes.

package require ztcl::browser
namespace import ztcl::browser
lassign $argv url
browser configure -args --no-sandbox
if {[set c [auto_execok chromium]] ne ""} { browser configure -chromium [lindex $c 0] }
namespace eval ::ztcl::browser::dsl {
    proc must {cond detail} {if {![uplevel 1 [list expr $cond]]} {error $detail}}
}
browser suite {
    page ${url}widgets/listbox/ -size 1280x900 {
        test "a script taller than the window grows it" -timeout 60000 {
            eval {document.querySelector("#live-listbox").scrollIntoView(); document.querySelector("#live-listbox .ld-still, #live-listbox img, #live-listbox")?.click()}
            expect visible "#live-listbox textarea"
            wait 3000
            set before [eval {(() => { const f = document.querySelector("#live-listbox .ld-frame"); const r = f.getBoundingClientRect(); return Math.round(r.width) + "x" + Math.round(r.height); })()}]
            eval {(() => { const ta = document.querySelector("#live-listbox textarea"); ta.value = "for {set i 0} {$i < 30} {incr i} { pack [ttk::button .b$i -text \"Button $i\"] }"; ta.dispatchEvent(new Event("input")); })()}
            wait 4000
            set after [eval {(() => { const f = document.querySelector("#live-listbox .ld-frame"); const r = f.getBoundingClientRect(); return Math.round(r.width) + "x" + Math.round(r.height); })()}]
            puts "before $before after $after"
            lassign [split $before x] w0 h0
            lassign [split $after x] w1 h1
            must {$h1 > $h0} "the window stayed $after"
        }
    }
}
