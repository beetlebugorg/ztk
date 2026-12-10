# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Measures the live cells of the contact sheets (assets/sheet.js) in a
# headless Chromium, with the CPU 4 times slower, as a mid-range phone:
# the time from the load of the page to each live cell, and the memory
# of the wasm of each cell. It runs each page in the mode "one" (one live
# cell) and "all" (each live cell), and checks that each cell went live
# and that no cell failed.
#
#   ztcl --allow file,channels,socket,package,clock,event,exec --tclsh \
#       tools/site-live.tcl BASE ?PAGE ...?
#
# BASE is the URL of the site that tools/site.tcl builds, with a "/" at
# its end. The pages default to four pages of the widget reference. It
# prints one line for each page and mode, and exits 1 on a fault.

package require ztcl::browser

set base [lindex $argv 0]
set pages [lrange $argv 1 end]
if {$base eq ""} {
    puts stderr "usage: tools/site-live.tcl BASE ?PAGE ...?"
    exit 2
}
if {![llength $pages]} { set pages {reference/button/ reference/text/ reference/ttk-treeview/ reference/canvas/} }

set bad 0
set p [ztcl::browser open about:blank -size 1280x800]
ztcl::browser::Call [ztcl::browser::Get $p] Emulation.setCPUThrottlingRate [ztcl::json object rate 4]
foreach page $pages {
    foreach mode {one all} {
        ztcl::browser goto $p "$base$page?sheet=$mode" -timeout 60000
        set want [ztcl::browser eval $p [expr {$mode eq "one" ? "1" : {document.querySelectorAll(".ztk-sheet li[data-live]").length}}]]
        set end [expr {[clock milliseconds] + 120000}]
        while {[clock milliseconds] < $end} {
            set got [ztcl::browser eval $p {(globalThis.ztkSheet?.live.length ?? 0) + (globalThis.ztkSheet?.failed.length ?? 0)}]
            if {$got >= $want} break
            ztcl::browser wait 250
        }
        set live [ztcl::browser eval $p {JSON.stringify(globalThis.ztkSheet?.live ?? [])}]
        set bytes [ztcl::browser eval $p {(globalThis.ztkSheet?.bytes ?? []).reduce((a, b) => a + b, 0)}]
        set failed [ztcl::browser eval $p {JSON.stringify(globalThis.ztkSheet?.failed ?? [])}]
        set heap [ztcl::browser eval $p {Math.round((performance.memory?.usedJSHeapSize ?? 0) / 1048576)}]
        set n [llength [ztcl::json parse $live]]
        set ok [expr {$n == $want && $failed eq {[]}}]
        if {!$ok} { set bad 1 }
        puts [format "%s %-26s %-3s %d/%d live at %s ms, wasm %d MB, JS heap %d MB%s" \
            [expr {$ok ? "ok" : "FAIL"}] $page $mode $n $want [join [ztcl::json parse $live] ,] \
            [expr {$bytes / 1048576}] $heap [expr {$failed eq {[]} ? "" : " failed: $failed"}]]
    }
}
ztcl::browser close $p
exit $bad
