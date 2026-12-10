# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Tests the search panel of the built docs site in a headless Chromium,
# with the test language of ztcl::browser: the pane of a widget command
# shows the sample or the picture of the widget and the part of its
# reference page with a code block (docs/site/search-ext.tcl,
# pane/N.txt), the keys move the selection and the pane follows, and a
# phone of 390 px folds the pane below the result. URL is a page of the
# site, served over HTTP.
#
#     (cd site && python3 -m http.server 8123) &
#     ztcl --allow file,channels,socket,package,clock,event,exec --tclsh tests/site-search.tcl chromium http://127.0.0.1:8123/overview/
#
# The exit code is 0 when each test passes, and 1 when a test fails.

package require ztcl::browser
namespace import ztcl::browser
lassign $argv chrome url

browser configure -args --no-sandbox
if {$chrome ne ""} {
    set path [auto_execok $chrome]
    browser configure -chromium [expr {$path ne "" ? [lindex $path 0] : $chrome}]
}

namespace eval ::ztcl::browser::dsl {
    proc must {cond detail} {if {![uplevel 1 [list expr $cond]]} {error $detail}}
    # Types QUERY in the field, and waits for the pane of the first result.
    proc ask {query} {
        eval {(() => { const f = document.getElementById("site-q"); f.value = ""; f.dispatchEvent(new Event("input")); })()}
        type #site-q $query
        expect visible #fm-o0
        expect visible ".fm-pane-body"
        wait 150
    }
    proc sel {} {wait 60; eval {document.getElementById("site-q").getAttribute("aria-activedescendant")}}
}

browser suite {
    page $url -size 1280x900 {
        foreach {q title slug} {button button button scale scale scale ttk::combobox ttk::combobox ttk-combobox} {
            test "the pane of \"$q\" shows the picture of the widget and its page" -timeout 30000 {
                eval {document.getElementById("site-q").focus()}
                ask $q
                must {[eval {document.querySelector("#fm-o0 .fm-title").textContent}] eq $title} "first result: [eval {document.querySelector('#fm-o0 .fm-title').textContent}]"
                expect visible "#fm-pane .fm-part pre"
                expect visible "#fm-pane .ztk-sheet img"
                set img [eval {(() => { const i = document.querySelector("#fm-pane .ztk-sheet img"); return [i.getAttribute("src"), i.alt, i.loading].join("|"); })()}]
                lassign [split $img |] src alt loading
                # The sample of tools/samples.tcl in the look of the system, or the
                # picture of the reference with the default options.
                must {[string match */assets/samples/$slug/linux-light.png $src] || [string match */assets/looks/$slug/default-light.png $src]} "src $src"
                must {$alt ne ""} "no alt text"
                set w 0
                for {set n 0} {$n < 40 && $w == 0} {incr n} {
                    wait 100
                    set w [eval {document.querySelector("#fm-pane .ztk-sheet img").naturalWidth}]
                }
                must {$w > 0} "the picture did not load"
            }
        }
        test "the pane follows the keys, and Escape twice closes" -timeout 30000 {
            ask canvas
            key ArrowDown
            must {[sel] eq "fm-o1"} "Down selects [sel]"
            wait 200
            set t [eval {document.querySelector("#fm-o1 .fm-title").textContent}]
            must {[eval {document.querySelector("#fm-pane .fm-pane-head a").textContent}] eq $t} "the pane does not follow"
            key Escape
            key Escape
            wait 150
            must {[eval {document.getElementById("site-q").getAttribute("aria-expanded")}] eq "false"} "the panel is open"
        }
    }
    # The front page has no fm.css: the pane still lays out its parts
    # (the rules are in site.css).
    page [regsub {[^/]+/$} $url {}] -size 1280x900 {
        test "the pane of the front page lays out the sheet of a widget" -timeout 30000 {
            eval {document.getElementById("site-q").focus()}
            ask button
            expect visible "#fm-pane .ztk-sheet"
            set css [eval {(() => { const u = getComputedStyle(document.querySelector("#fm-pane .ztk-sheet")); return u.display + " " + u.listStyleType; })()}]
            must {$css eq "flex none"} "the sheet of the pane has $css, not flex none"
        }
    }
    page $url -size 390x844 {
        test "a phone folds the pane below the result" -timeout 30000 {
            click .fm-find
            expect visible #site-q
            ask button
            expect visible ".fm-fold .ztk-sheet img"
            must {[eval {document.documentElement.scrollWidth}] <= 390} "the page is wider than the screen"
        }
    }
}
