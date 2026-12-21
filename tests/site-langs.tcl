# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Tests the switch of the programming language of the built docs site
# (docs/site/tabs.js) in a headless Chromium. For each page of the list,
# and for each language of the menu:
#
# - the menu is in the top bar, with the same languages in the same order;
# - each tab group shows the tab of the language, or a note that says
#   which language it shows in its place;
# - each tab group shows one block, has no tab list, and has a name that
#   says what the example is (ztk#2333);
# - a page with code and no tab group says that its code is in Tcl only;
# - the language stays from page to page.
#
# URL is the root of the site, served over HTTP:
#
#     (cd site && python3 -m http.server 8123) &
#     ztcl --allow file,channels,socket,package,clock,event,exec --tclsh tests/site-langs.tcl chromium http://127.0.0.1:8123/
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
    # Chooses LANG in the menu, as a reader does.
    proc pick {lang} {
        eval [string map [list LANG $lang] {(() => { const m = document.querySelector(".lang-switch select"); m.value = "LANG"; m.dispatchEvent(new Event("change")); })()}]
        wait 100
    }
    # The groups that show neither the tab of LANG nor a note.
    proc silent {lang} {
        eval [string map [list LANG $lang] {(() => [...document.querySelectorAll(".tabs")].filter((g) => {
            const on = g.querySelector(":scope > input[data-tab]:checked");
            return !(on && on.dataset.tab === "LANG") && !g.querySelector(":scope > .lang-note");
        }).length)()}]
    }
}

set langs {Tcl {C (ztk)} Zig Go Rust {Tk C API}}
browser suite {
    foreach p {reference/checkbutton/ reference/button/ widgets/text/ widgets/basic/ animation/ commands/terminal/} {
        page $url$p -size 1280x900 {
            test "$p: the menu, and each group in each language" -timeout 60000 {
                expect visible ".lang-switch select"
                set have [eval {[...document.querySelectorAll(".lang-switch option")].map((o) => o.value).slice(0, 6).join(" ")}]
                must {$have eq $langs} "the menu has $have"
                set groups [eval {document.querySelectorAll(".tabs").length}]
                foreach lang $langs {
                    pick $lang
                    must {[silent $lang] == 0} "$lang: [silent $lang] groups show another language with no note"
                    # One block for each group, no tab list, and a name
                    # that is more than a language (ztk#2333).
                    set bad [eval {(() => [...document.querySelectorAll(".tabs")].filter((g) => {
                        const shown = [...g.querySelectorAll(":scope > .tab")].filter((t) => !t.hidden && t.offsetParent !== null);
                        const on = g.querySelector(":scope > input[data-tab]:checked")?.dataset.tab;
                        const name = g.getAttribute("aria-label") ?? "";
                        return shown.length !== 1 || g.querySelector("[role=tablist]") || g.getAttribute("role") !== "group" || !name.endsWith(`, in ${on}`) || name === on;
                    }).length)()}]
                    must {$bad == 0} "$lang: $bad groups have a tab list, no name, or more than one block"
                    if {$groups == 0 && $lang ne "Tcl"} {
                        must {[eval {document.querySelector(".lang-note") !== null}]} "$lang: a page with Tcl only has no note"
                    }
                }
            }
        }
    }
    page ${url}reference/button/ -size 1280x900 {
        test "the language stays from page to page" -timeout 30000 {
            expect visible ".lang-switch select"
            pick Go
            goto ${url}reference/label/
            expect visible ".lang-switch select"
            wait 200
            must {[eval {document.querySelector(".lang-switch select").value}] eq "Go"} "the next page has [eval {document.querySelector('.lang-switch select').value}]"
            must {[silent Go] == 0} "a group of the next page is not in Go"
        }
    }
}
