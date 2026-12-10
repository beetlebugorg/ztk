# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Checks the contact sheet of the pages of the widget reference of the
# ztk site (z::sheet of docs/site/fm/ztk.tcl) in a headless Chromium, with the
# test blocks of ztcl::browser:
#
#   ztcl --allow file,channels,socket,package,clock,event,exec --tclsh \
#       tools/site-sheet.tcl BASE ?SHOTS?
#
# BASE is the URL of the ztk site that tools/site.tcl builds, with a "/"
# at its end. For each page, at 1280 by 800 and at 390 by 844, it checks:
#
# - the sheet is right below the <h1>, and the guide link or the
#   summary follows it;
# - each picture of the sheet has loaded, and links to a PNG file;
# - the bottom of the sheet is in the first screen (above the fold).
#
# With SHOTS, a folder, it writes a picture of the first screen of each
# view there. It prints one line for each test and exits 1 on a fault.

package require ztcl::browser
namespace import ztcl::browser

lassign $argv base shots
if {$base eq ""} {
    puts stderr "usage: tools/site-sheet.tcl BASE ?SHOTS?"
    exit 2
}
if {$shots ne ""} { file mkdir $shots }

# The pages: a widget with states, a widget with content, a menu, and a
# dialog.
set pages {reference/ttk-button/ reference/text/ reference/menu/ reference/tk_messageBox/}
set sizes {1280x800 390x844}

# The facts of the sheet as a JSON object: the count of the pictures,
# the count that loaded, the count of the links to a PNG file, the
# bottom of the sheet, the height of the screen, and the tags of the
# element before and after the sheet.
set facts {(() => {
  const s = document.querySelector("ul.ztk-sheet");
  if (!s) return JSON.stringify({sheet: 0});
  const imgs = [...s.querySelectorAll("img")];
  const links = [...s.querySelectorAll("a")].filter(a => /\.png$/.test(a.getAttribute("href")));
  const prev = s.previousElementSibling, next = s.nextElementSibling;
  return JSON.stringify({sheet: 1, imgs: imgs.length,
    loaded: imgs.filter(i => i.complete && i.naturalWidth > 0).length,
    links: links.length, bottom: Math.ceil(s.getBoundingClientRect().bottom),
    screen: innerHeight, prev: prev ? prev.tagName : "", next: next ? next.className : ""});
})()}

proc field {json key} {
    if {![regexp "\"$key\":(\"\[^\"\]*\"|\[0-9\]+)" $json -> v]} { error "no $key in $json" }
    string trim $v \"
}

browser suite {
    foreach p $pages {
        foreach size $sizes {
            test "$p $size" {
                page $base$p -size $size {
                    expect visible ul.ztk-sheet
                    # The pictures load after the first paint.
                    set j ""
                    for {set n 0} {$n < 50} {incr n} {
                        set j [eval $facts]
                        if {[field $j sheet] && [field $j loaded] == [field $j imgs]} break
                        browser wait 100
                    }
                    if {![field $j sheet]} { error "no sheet" }
                    if {[field $j imgs] < 6} { error "[field $j imgs] pictures, 6 or more expected: $j" }
                    if {[field $j loaded] != [field $j imgs]} { error "a picture did not load: $j" }
                    if {[field $j links] != [field $j imgs]} { error "a picture has no link to its PNG file: $j" }
                    if {[field $j prev] ne "H1"} { error "the sheet is not right below the h1: $j" }
                    if {[field $j next] ni {ref-lead ref-links}} { error "the summary or the guide link does not follow the sheet: $j" }
                    if {[field $j bottom] > [field $j screen]} {
                        error "the sheet ends at [field $j bottom], below the first screen of [field $j screen]"
                    }
                    if {$shots ne ""} {
                        shot [file join $shots [file tail [string trimright $p /]]-$size.png]
                    }
                }
            }
        }
    }
}
