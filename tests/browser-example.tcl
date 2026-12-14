# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks examples/browser/main.tcl in ztk --headless. main.tcl sources this
# file with `-test`; tests/browser-example.sh runs it in the light and the
# dark scheme. The checks use input as a user gives it (`ztk::inject`):
# the + button, the close button, and a drag of a tab; text in the address
# bar and its suggestions; the back button and the star; the » menu of
# the bookmarks at two widths; a move of the toolbar items in the
# customize mode, the saved layout, and Reset; and the window at its
# smallest size. It prints one line for each check and exits with 1 when a
# check fails.

set ::failed 0
proc ok {name cond} { puts "[expr {$cond ? "ok" : "FAIL"}]: $name"; if {!$cond} { set ::failed 1 } }
# The point DX, DY in widget W, in the logical pixels of the window.
proc at {w {dx -1} {dy -1}} {
    if {$dx < 0} { set dx [expr {[winfo width $w] / 2}] }
    if {$dy < 0} { set dy [expr {[winfo height $w] / 2}] }
    list [expr {[winfo rootx $w] - [winfo rootx .] + $dx}] [expr {[winfo rooty $w] - [winfo rooty .] + $dy}]
}
proc click {w args} {
    lassign [at $w {*}$args] x y
    ztk::inject . motion $x $y
    ztk::inject . press 1 $x $y
    ztk::inject . release 1 $x $y
    update
}
proc drag {from to} {
    lassign $from ax ay
    lassign $to bx by
    ztk::inject . motion $ax $ay
    ztk::inject . press 1 $ax $ay
    for {set k 1} {$k <= 10} {incr k} {
        ztk::inject . motion [expr {$ax + ($bx - $ax) * $k / 10}] [expr {$ay + ($by - $ay) * $k / 10}] -state 256
        update
    }
    ztk::inject . release 1 $bx $by
    update
}
proc luma {c} { lassign [winfo rgb . $c] r g b; expr {(0.299*$r + 0.587*$g + 0.114*$b) / 257} }
proc tabCount {} { llength $::tabs::order }
proc tabTitle {id} { $::tabs::bar.t$id.title cget -text }
proc title {} { tabTitle $::tabs::current }
proc address {} { set ::address::text }

update
set dark [expr {[ztk::style scheme] eq "dark"}]

# ---- the start ----

ok "one tab at the start" [expr {[tabCount] == 1}]
ok "the first page is Orbit Weather" [string match "Orbit Weather*" [title]]
ok "the address bar shows its address" [expr {[address] eq "orbit.example/today"}]
ok "forward is off at the end of the history" [expr {[.toolbar.forward cget -state] eq "disabled"}]
ok "the page fits the scheme" [expr {$dark ? [luma [.page cget -background]] < 96 : [luma [.page cget -background]] > 160}]
ok "the page has the text font, not the fixed one" [expr {[font actual [.page cget -font] -family] eq [font actual TkDefaultFont -family]}]

# ---- the tabs ----

click $::tabs::bar.new
ok "+ opens a tab" [expr {[tabCount] == 2}]
ok "the new tab is current" [expr {$::tabs::current eq [lindex $::tabs::order end]}]
ok "a new tab has an empty address" [expr {[address] eq ""}]

# Text in the address bar: the suggestions, then Down and Return.
click .toolbar.address.e
ztk::inject . text fern
update
ok "typing shows the suggestions" [expr {[winfo ismapped .suggest] && [llength $::address::rows] > 0}]
ok "a suggestion names Fern Recipes" [expr {[lsearch -glob $::address::rows "*Fern Recipes*"] >= 0}]
ztk::inject . key Return
update
ok "Return opens the first suggestion" [string match "Fern Recipes*" [title]]
ok "the suggestions close" [expr {![winfo ismapped .suggest]}]

# A link of the page, then back.
set before [address]
nav::open harbor.example/tides
update
ok "a second page in the tab" [string match "Harbor Maps*" [title]]
click .toolbar.back
ok "back goes to the page before" [expr {[address] eq $before}]
click .toolbar.forward
ok "forward comes back" [string match "Harbor Maps*" [title]]

# A link: the accent of the scheme, a fill under the pointer, the dark
# accent while it is down, and no selection from a drag (ztk#1862).
proc linkTags {} {
    set i [lindex [.page tag ranges link1] 0]
    lsearch -all -inline [.page tag names "$i + 1c"] link*
}
set accent [expr {[ztk::style scheme] eq "dark" ? "#f2a36c" : "#a3360e"}]
ok "a link has the accent" [expr {[.page tag cget link -foreground] eq $accent}]
lassign [.page bbox "[lindex [.page tag ranges link1] 0] + 1c"] lx ly
incr lx 2; incr ly 3
event generate .page <Motion> -x $lx -y $ly
event generate .page <Enter> -x $lx -y $ly
update
ok "a hover fills the link" [expr {"linkhover" in [linkTags]}]
event generate .page <ButtonPress-1> -x $lx -y $ly
update
ok "a press gives the dark accent" [expr {"linkpress" in [linkTags] && [.page tag cget linkpress -foreground] ne "#000000"}]
event generate .page <B1-Motion> -x [expr {$lx + 40}] -y $ly
update
ok "a drag from a link selects no text" [expr {[.page tag ranges sel] eq ""}]
set before [address]
event generate .page <ButtonRelease-1> -x $lx -y $ly
update
ok "the release opens the link" [expr {[address] ne $before && "linkpress" ni [linkTags]}]
click .toolbar.back

# No fill of the chrome is --line: it is near black in the light scheme,
# so a pressed bookmark went dark (ztk#1862).
set f [open [file join [file dirname [info script]] .. examples browser browser.css]]
set css [read $f]
close $f
ok "no fill of browser.css is --line" [expr {![regexp {background(-color)?:\s*var\(--line\)} $css]}]

# The star: the page goes in the bookmarks, and the star fills.
set n0 [llength $::bookmarks::list]
click .toolbar.star
ok "the star adds a bookmark" [expr {[llength $::bookmarks::list] == $n0 + 1}]
ok "the star is filled on a bookmarked page" [expr {[.toolbar.star cget -image] eq "icon-star-on"}]

# A drag of the first tab to the right of the second.
set first [lindex $::tabs::order 0]
set second [lindex $::tabs::order 1]
set w1 $::tabs::bar.t$first
lassign [at $w1] x y
drag [list $x $y] [list [expr {$x + [winfo width $w1] + 20}] $y]
ok "a drag moves the tab" [expr {[lindex $::tabs::order 1] eq $first && [lindex $::tabs::order 0] eq $second}]
ok "the dragged tab is in its slot after the drop" [expr {[winfo x $w1] > [winfo x $::tabs::bar.t$second]}]

# Many tabs: each has at least the smallest width, the titles end with
# an ellipsis, and the list of tabs shows when they do not all fit.
for {set i 0} {$i < 14} {incr i} { app::newTab; nav::open copper.example/kitchen }
update
set id $::tabs::current
set t $::tabs::bar.t$id.title
ok "16 tabs" [expr {[tabCount] == 16}]
ok "a tab is at least $::tabs::min wide" [expr {[winfo width $::tabs::bar.t$id] >= $::tabs::min - $::tabs::gap}]
ok "a long title is shorter than its text" [expr {[winfo width $t] < [font measure [$t cget -font] [$t cget -text]]}]
ok "the list of all tabs shows" [winfo ismapped $::tabs::bar.all]
ok "the current tab shows" [winfo ismapped $::tabs::bar.t$id]

# The close button of the current tab.
click $::tabs::bar.t$id.close
ok "× closes the tab" [expr {[tabCount] == 15 && $id ni $::tabs::order}]
foreach id [lrange $::tabs::order 2 end] { tabs::close $id }
update
ok "the list of all tabs hides when they fit" [expr {![winfo ismapped $::tabs::bar.all]}]

# ---- the bookmarks at two widths ----

wm geometry . 1400x600
update
set wide [$::bookmarks::bar.more.m index end]
wm geometry . 640x500
update
ok "» shows in a narrow window" [winfo ismapped $::bookmarks::bar.more]
set narrow [$::bookmarks::bar.more.m index end]
ok "» has more bookmarks when the window is narrow" [expr {$wide eq "none" || $narrow > $wide}]
set last [lindex [lsearch -all -inline -not [pack slaves $::bookmarks::bar] *.more] end]
ok "the last bookmark ends before »" [expr {[winfo x $last] + [winfo width $last] <= [winfo x $::bookmarks::bar.more]}]
wm geometry . 1000x600
update

# ---- the toolbar ----

toolbar::customize 1
update
ok "the palette shows in the customize mode" [winfo ismapped .palette]
ok "the palette has Home" [winfo exists .palette.items.home]
drag [at .palette.items.home] [at .toolbar.reload [expr {[winfo width .toolbar.reload] - 2}]]
ok "a drag puts Home in the toolbar after Reload" [expr {[lsearch $::toolbar::layout home] == [lsearch $::toolbar::layout reload] + 1}]
ok "Home shows" [winfo ismapped .toolbar.home]
drag [at .toolbar.downloads] [at .palette.items]
ok "a drag to the palette takes Downloads out" [expr {"downloads" ni $::toolbar::layout && ![winfo ismapped .toolbar.downloads]}]
drag [at .toolbar.address 4 -1] [at .palette.items]
ok "the address bar stays in the toolbar" [expr {"address" in $::toolbar::layout}]
set f [open $::toolbar::file]
set saved [string trim [read $f]]
close $f
ok "the layout is saved" [expr {$saved eq $::toolbar::layout}]
ok "the saved layout loads again" [expr {[toolbar::load] eq $::toolbar::layout}]
click .palette.reset
ok "Reset gives the first layout" [expr {$::toolbar::layout eq $::toolbar::defaults}]
click .palette.done
ok "Done closes the palette" [expr {![winfo ismapped .palette]}]

# ---- the smallest window ----

wm geometry . 420x300
update
set right [expr {[winfo width .toolbar]}]
set inside 1
foreach name $::toolbar::layout {
    set w .toolbar.$name
    if {[winfo x $w] + [winfo width $w] > $right} { set inside 0 }
}
ok "each toolbar item is in the smallest window" $inside
ok "the address bar keeps some room" [expr {[winfo width .toolbar.address] >= 80}]
ok "each tab shows in the smallest window" [expr {[winfo x $::tabs::bar.new] + [winfo width $::tabs::bar.new] <= [winfo width $::tabs::bar]}]
wm geometry . 1000x600
update

# The Network panel (network.tcl) with requests made here: the views of
# Chromium give them in a run with the grant.
toplevel .nt
network::init .nt.net
pack .nt.net -fill both -expand 1
frame .nt.view
foreach id {a b} { network::watch $id .nt.view }
set ::network::on 1
network::show a
proc req {url type status bytes {error ""}} {
    dict create id 1 method GET url $url type $type status $status mime text/plain bytes $bytes start 10.0 response 20.0 end 42.4 error $error
}
network::add a [req https://example.com/ mainframe 200 512]
network::add a [req https://example.com/app.js?v=2 script 200 4096]
network::add a [req https://example.com/gone.png image 0 0 canceled]
network::add b [req https://other.example/ mainframe 200 100]
set rows [.nt.net.list children {}]
ok "the panel lists the 3 requests of tab a" [expr {[llength $rows] == 3}]
ok "the name of the page is its host" [expr {[.nt.net.list item [lindex $rows 0] -text] eq "example.com"}]
ok "the name of a file is the last part of its path" [expr {[.nt.net.list item [lindex $rows 1] -text] eq "app.js"}]
ok "the values of a request" [expr {[.nt.net.list item [lindex $rows 1] -values] eq {200 script {4.0 kB} {32 ms}}}]
ok "a request with an error shows the error" [expr {[lindex [.nt.net.list item [lindex $rows 2] -values] 0] eq "canceled"}]
network::show b
ok "tab b shows its own request" [expr {[llength [.nt.net.list children {}]] == 1}]
network::add b [req https://other.example/next mainframe 200 100]
ok "a new page of the tab starts a new list" [expr {[llength [.nt.net.list children {}]] == 1 && [.nt.net.list item [lindex [.nt.net.list children {}] 0] -text] eq "next"}]
network::clear
ok "Clear empties the list" [expr {[llength [.nt.net.list children {}]] == 0}]
destroy .nt

exit $::failed
