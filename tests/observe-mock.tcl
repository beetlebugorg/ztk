# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Drives four flows of the observe mock-up (examples/observe-mock) with
# ztk::inject, as a person does with the keys and the mouse:
#   1. the palette: Ctrl-K, a fuzzy text, Enter jumps to a thread;
#   2. a drill-down from the overview to a thread, a proc, and a socket,
#      up with Escape, and the history with the buttons;
#   3. pause, a step back with [, a click on the timeline, and resume;
#   4. a click on a connection opens its traffic, with masked secrets,
#      and "Copy as curl".
# tests/observe-mock.sh runs main.tcl with `-freeze 20 -test` and this
# file. It prints one line for each check and exits with 1 when a check
# fails.
set ::failed 0
proc ok {name cond} {
    puts "[expr {$cond ? "ok" : "FAIL"}]: $name"
    if {!$cond} { set ::failed 1 }
}
proc press {k {state 0}} { ztk::inject . key $k -state $state; update }
proc at {w {dx 0.5} {dy 0.5}} {
    list [expr {[winfo rootx $w] - [winfo rootx .] + int([winfo width $w] * $dx)}] \
         [expr {[winfo rooty $w] - [winfo rooty .] + int([winfo height $w] * $dy)}]
}
proc click {w {dx 0.5} {dy 0.5}} {
    lassign [at $w $dx $dy] x y
    ztk::inject . motion $x $y
    ztk::inject . press 1 $x $y
    ztk::inject . release 1 $x $y
    update
}
update

# 1. The palette.
press k 4
ok "palette opens" [expr {$::pal(open) && [winfo ismapped .pal] && [focus] eq ".pal.h.e"}]
ztk::inject . text "thr3 iso"
update
ok "palette ranks thread3 first" [string match "thread3*" [lindex $::pal(items) 0 1]]
press Down
press Up
press Return
ok "palette closes" [expr {!$::pal(open) && ![winfo ismapped .pal]}]
ok "palette jumps to thread3" [expr {[lindex $::route end] eq {thread thread3}}]
ok "detail pane shows thread3" [string match "thread3*" [.app.body.pw.side.thread.head.t cget -text]]
ok "breadcrumb ends at thread3" [string match "thread3*" [.app.body.pw.main.crumbs.path.c2 cget -text]]
press Escape
ok "escape goes back to the overview" [expr {[llength $::route] == 1 && ".app.body.pw.side" ni [.app.body.pw panes]}]

# 2. Drill down with the keys, and back.
press 1
ok "the key 1 shows the overview" [expr {$::view eq "overview"}]
press Down
press Down
ok "arrows move the selection" [expr {$::sel(overview) eq "thread2"}]
ok "the selected row has the class" [expr {"selected" in [ztk::class .app.body.pw.main.content.overview.list.rthread2]}]
press Return
ok "enter opens thread2" [expr {[lindex $::route end] eq {thread thread2}}]
ok "the hot procs get the focus" [expr {[focus] eq ".app.body.pw.side.thread.hot"}]
press Return
ok "enter opens ::net::poll" [expr {[lindex $::route end] eq {proc ::net::poll}}]
ok "the script marks the running line" [expr {[llength [.app.body.pw.side.proc.src tag ranges run]] == 2}]
press Return
ok "enter opens sock5" [expr {[lindex $::route end] eq {conn sock5}}]
ok "the breadcrumb has five parts" [winfo exists .app.body.pw.main.crumbs.path.c4]
press BackSpace
ok "backspace goes back to the proc" [expr {[lindex $::route end] eq {proc ::net::poll}}]
click .app.body.pw.main.crumbs.fwd
ok "forward goes to sock5 again" [expr {[lindex $::route end] eq {conn sock5}}]
click .app.body.pw.main.crumbs.path.c2
ok "a click on a crumb goes to thread2" [expr {[lindex $::route end] eq {thread thread2}}]
press Escape
press Escape
press Escape
ok "escape goes up to the overview" [expr {[llength $::route] == 1}]
click .app.body.pw.main.content.overview.list.rvm1.name
ok "a click selects vm1" [expr {$::sel(overview) eq "vm1"}]
focus .app.body.pw.main.crumbs.filter
ztk::inject . text "iso"
update
ok "the filter keeps one row" [expr {$::rows(overview) eq "thread3"}]
ok "the filtered rows are hidden" [expr {![winfo ismapped .app.body.pw.main.content.overview.list.rmain]}]
press Escape
ok "escape clears the filter" [expr {[llength $::rows(overview)] == 6}]

# 3. Pause and scrub.
set t_live [.app.tl.h.time cget -text]
press p
ok "p pauses" [expr {$::paused && [string match "*Paused*" [.app.bar.status cget -text]]}]
press bracketleft
press bracketleft
press bracketleft
ok "\[ steps back three samples" [expr {$::back == 3}]
ok "the time of the view moves back" [expr {[.app.tl.h.time cget -text] ne $t_live}]
ok "the timeline says paused" [string match "*PAUSED*0.6 s behind*" [.app.tl.h.state cget -text]]
set before [dict get [snap] tick]
set ::stopped 1
clock_tick
clock_tick
ok "new samples do not move a paused view" [expr {[dict get [snap] tick] == $before}]
click .app.tl.c 0.25 0.5
ok "a click on the timeline scrubs far back" [expr {$::back > 50}]
press bracketright
ok "\] steps forward" [expr {$::paused}]
press p
ok "p resumes at live" [expr {!$::paused && $::back == 0 && [string match "*LIVE*" [.app.tl.h.state cget -text]]}]

# 4. A connection and its traffic.
press 3
ok "the key 3 shows the network" [expr {$::view eq "network"}]
click .app.body.pw.main.content.network.list.rsock7.id
ok "a click opens sock7" [expr {[lindex $::route end] eq {conn sock7}}]
ok "the request shows POST" [string match "POST *" [.app.body.pw.side.conn.nb.req get 1.0 1.end]]
click .app.body.pw.main.content.network.list.rsock5.id
set req [.app.body.pw.side.conn.nb.req get 1.0 end]
ok "the request of sock5 masks Authorization" [expr {[string match "*Authorization: Bearer •••••••• masked*" $req] && ![string match "*eyJ*" $req]}]
ok "the request of sock5 masks Cookie" [expr {![string match "*8f2c1b7e*" $req]}]
.app.body.pw.side.conn.nb select 1
update
ok "the response tab masks Set-Cookie" [expr {![string match "*9a1f3*" [.app.body.pw.side.conn.nb.resp get 1.0 end]]}]
click .app.body.pw.side.conn.act.curl
set clip [clipboard get]
ok "copy as curl gives the command" [string match "curl -X GET 'https://api.example.test/v2/items?page=3'*" $clip]
ok "copy as curl masks the secrets" [expr {[string match "*Authorization: <masked>*" $clip] && ![string match "*eyJ*" $clip]}]
ok "copy as curl confirms" [string match "*Copied curl*" [.app.body.pw.side.conn.act.msg cget -text]]

# The designed states and the theme.
set_mode disconnected
update
ok "disconnected shows its card" [expr {[winfo ismapped .discon] && [string match "*Disconnected*" [.app.bar.status cget -text]]}]
click .discon.a.r
ok "reconnect goes live" [expr {$::mode eq "live" && ![winfo ismapped .discon]}]
set_mode empty
go_view network
update
ok "empty shows the empty card" [winfo ismapped .empty_network]
set_mode live
press t
ok "t forces the light theme" [expr {$::theme eq "light" && [scheme] eq "light"}]
press t
ok "t forces the dark theme" [expr {$::theme eq "dark" && [scheme] eq "dark"}]
press t
ok "t follows the system again" [expr {$::theme eq "system"}]

exit $::failed
