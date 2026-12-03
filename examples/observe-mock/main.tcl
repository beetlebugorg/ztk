# SPDX-License-Identifier: BSD-2-Clause
#! Observe mock-up: a clickable model of the window panel `ztk observe`.
#!
#! This is a mock-up for a review of the design (docs/dev/observe.md of
#! ztcl). It reads no program. data.tcl makes up a program with moving
#! values, and this file draws the panel and runs its interactions: the
#! views, the detail pane, the drill-down with a breadcrumb and a history,
#! the palette, the filters, the pause and the timeline, the theme, and
#! the designed states.
#!
#! The window is one column: the toolbar, the summary tiles, the body, and
#! the timeline. The body has the list of views and a ttk::panedwindow
#! with the main pane and the detail pane. app.css lays out each frame
#! with a class (display: flex) and gives each color. charts.tcl draws the
#! charts on canvases.
#!
#! The route is a list of crumbs: the first one is a view, and the next
#! ones are a node, a proc, or a connection. The detail pane shows the
#! last crumb. Back and forward walk a history of routes.
#!
#!   ztk examples/observe-mock/main.tcl ?options?
#!
#! -freeze N     Runs N samples and stops the clock, for a stable picture.
#! -size WxH     The size of the window, 1100x700 by default.
#! -view NAME    overview, events, network, memory, or frames.
#! -route LIST   Crumbs after the view: thread=thread2,proc=::net::poll.
#! -palette TEXT Opens the palette with the text. An underscore is a space.
#! -back N       Pauses the view N samples behind live.
#! -state NAME   empty or disconnected.
#! -test FILE    Sources FILE after the start (tests/observe-mock.tcl).
#! -exit-after MS Stops the clock after MS milliseconds, so the script ends.

# The folder of this file. The web build has no `file normalize`, and
# the path of `info script` is enough for `source` (#923).
set here [file dirname [info script]]
source [file join $here data.tcl]
source [file join $here charts.tcl]

proc opt {name default} {
    set i [lsearch -exact $::argv $name]
    if {$i < 0} { return $default }
    lindex $::argv $i+1
}

set freeze [opt -freeze ""]
set size [opt -size 1100x700]

ztk::style load app.css
wm title . "Observe: app.tcl"
wm geometry . $size
wm minsize . 760 560

# ---- the tokens of app.css ----
# The light set is the first :root block, and the dark set is the :root
# block in the dark media query.
proc read_tokens {} {
    # The page of the site gives the text of app.css in ::app_css: an app
    # of the web build has no channels (#923).
    if {[info exists ::app_css]} {
        set css $::app_css
    } else {
        set f [open [file join $::here app.css]]
        set css [read $f]
        close $f
    }
    set i [string first ":root \{" $css]
    set light [string range $css [string first "\{" $css $i]+1 [string first "\}" $css $i]-1]
    set m [string first "prefers-color-scheme: dark" $css]
    set j [string first ":root \{" $css $m]
    set dark [string range $css [string first "\{" $css $j]+1 [string first "\}" $css $j]-1]
    foreach scheme {light dark} {
        set d {}
        foreach {- k v} [regexp -all -inline -- {--([a-z0-9-]+):\s*([^;]+);} [set $scheme]] { dict set d $k [string trim $v] }
        set ::tokens($scheme) $d
        set ::tokentext($scheme) [set $scheme]
    }
}
read_tokens
font create ChartFont -family Inter -size -10

# The theme: system, light, or dark. A forced scheme adds the :root block
# of that scheme again as the last stylesheet.
set ::theme system
set ::forced ""
proc scheme {} {
    expr {$::theme eq "system" ? [ztk::style scheme] : $::theme}
}
proc apply_theme {} {
    if {$::forced ne ""} { ztk::style remove $::forced; set ::forced "" }
    if {$::theme ne "system"} {
        set ::forced [ztk::style add ":root \{$::tokentext($::theme)\}"]
    }
    chart::palette $::tokens([scheme])
    set g [dict get {system "◐ Auto" light "☀ Light" dark "☾ Dark"} $::theme]
    .app.bar.theme configure -text [string range $g 2 end]
    ztk::tooltip .app.bar.theme "Theme: [string range $g 2 end]. Click or press T for the next one (Auto follows the system)."
    if {[winfo exists .app.body.pw.side.proc.src]} { source_tags .app.body.pw.side.proc.src }
    if {[winfo exists .app.body.pw.side.thread.src]} { source_tags .app.body.pw.side.thread.src }
    header_tags
    redraw
}
proc cycle_theme {} {
    set ::theme [dict get {system light light dark dark system} $::theme]
    apply_theme
}
bind . <<SchemeChanged>> { if {$::theme eq "system"} apply_theme }

# ---- helpers ----

proc w {cmd path classes args} {
    $cmd $path {*}$args
    if {$classes ne ""} { ztk::class $path add {*}$classes }
    return $path
}
proc L {path classes text args} { w label $path $classes -text $text -anchor w {*}$args }

# Binds a click on a widget and on each widget inside it.
proc clickable {path script {double ""}} {
    foreach c [concat $path [descendants $path]] {
        if {[winfo class $c] in {Button TButton Entry}} continue
        bind $c <Button-1> $script
        if {$double ne ""} { bind $c <Double-Button-1> $double }
    }
}
proc descendants {path} {
    set out {}
    foreach c [winfo children $path] { lappend out $c {*}[descendants $c] }
    return $out
}

# ---- the state of the view ----

set ::view overview
set ::route {{view overview}}
set ::hback {}
set ::hfwd {}
set ::paused 0
set ::back 0
set ::mode live
array set ::sel {overview main events after#14 network sock5 memory main frames 59 side ""}
array set ::filter {overview "" events "" network "" memory "" frames ""}
array set ::rows {}
set ::focuslist main
set ::views {overview events network memory frames}
array set ::viewname {overview Overview events "Event loop" network Network memory Memory frames Frames}
array set ::viewglyph {overview ◆ events ◇ network → memory ■ frames □}

# The snapshot that the view shows.
proc snap {} { model::at $::back }
proc node_of {s id} { dict get $s nodes $id }
proc conn_of {s id} { dict get $s conns $id }
proc ninfo {id key} { dict get $model::nodes $id $key }
proc cinfo {id key} { dict get $model::conns $id $key }
proc pinfo {p key} { dict get $model::procs $p $key }

proc visible_nodes {} {
    if {$::mode eq "empty"} { return {main} }
    return $model::order
}
proc visible_conns {s} {
    if {$::mode eq "empty"} { return {} }
    set out {}
    foreach c $model::connorder {
        if {[lindex [conn_of $s $c] 0]} { lappend out $c }
    }
    return $out
}
proc state_glyph {st} { dict get {busy ● run ▶ idle ○ wait ◌ open ● closed ○} $st }
proc node_label {id} {
    expr {$id eq "main" ? "main" : "$id [ninfo $id name]"}
}

# ---- the window ----

w frame .app app
pack .app -fill both -expand 1

# The toolbar.
w frame .app.bar toolbar
L .app.bar.logo logo "ob"
w frame .app.bar.t col
L .app.bar.t.title app-title "app.tcl"
L .app.bar.t.sub {mono muted} "pid 48211  ·  up 00:12:40  ·  level read"
L .app.bar.status {pill live} "● Live"
w frame .app.bar.g1 grow
w button .app.bar.search search -text "⌕  Jump to a thread, proc, or socket…" -command palette_open -anchor w
.app.bar.search configure -text "Jump to a thread, proc, socket, or command…        Ctrl K"
w frame .app.bar.g2 grow
w button .app.bar.pause icon -text "‖  Pause" -command toggle_pause
w button .app.bar.theme icon -text "Auto" -command cycle_theme
w menubutton .app.bar.review {} -text "States" -menu .app.bar.review.m
menu .app.bar.review.m -tearoff 0
foreach {m label} {live "Live data" empty "Empty program" disconnected "Disconnected"} {
    .app.bar.review.m add radiobutton -label $label -variable ::mode -value $m -command [list set_mode $m]
}
ztk::tooltip .app.bar.status "The state of the connection to the program."
ztk::tooltip .app.bar.search "The palette: a fuzzy find over threads, procs, sockets, and commands (Ctrl K)."
ztk::tooltip .app.bar.pause "Pause the view. The program runs on and the samples go on into the ring (P)."
ztk::tooltip .app.bar.review "Show a designed state of the panel, for review."

# The summary tiles.
w frame .app.sum summary
foreach {id cap target} {nodes Interpreters overview cu Compute overview mem Memory memory net Network network ev "Event loop" events fr Frames frames} {
    set t [w frame .app.sum.$id tile]
    L $t.cap section [string toupper $cap]
    w frame $t.r row
    L $t.r.v big "-"
    if {$id in {cu net}} {
        w canvas $t.r.c spark -width 56 -height 22 -highlightthickness 0 -borderwidth 0
    }
    L $t.sub muted "-"
    clickable $t [list go_view $target]
}
ztk::tooltip .app.sum.nodes "Interpreters, threads, isolates, and guests in the program."
ztk::tooltip .app.sum.cu "Compute units per second of the whole program. The line is the last 60 samples."
ztk::tooltip .app.sum.mem "Memory in use of all interpreters, and the sum of their limits."
ztk::tooltip .app.sum.net "Bytes per second in and out of all sockets."
ztk::tooltip .app.sum.ev "Timers and file events that are due now in the main event loop."
ztk::tooltip .app.sum.fr "The 99th percentile of the frame time of the ztk window, last 60 frames."

# The body: the views, the main pane, and the detail pane.
w frame .app.body body
w frame .app.body.nav nav
L .app.body.nav.h section "VIEWS"
set k 1
foreach v $::views {
    set n [w frame .app.body.nav.$v navitem]
    L $n.g navglyph $::viewglyph($v)
    L $n.n navname $::viewname($v)
    w frame $n.grow grow
    L $n.c count ""
    L $n.k key $k
    clickable $n [list go_view $v]
    ztk::tooltip $n "$::viewname($v) ($k)"
    incr k
}
w frame .app.body.nav.grow grow
w frame .app.body.nav.foot navfoot
L .app.body.nav.foot.a faint "attached  ·  protocol 1"
L .app.body.nav.foot.b faint "5 Hz  ·  ring 4 MiB  ·  0 drops"

ttk::panedwindow .app.body.pw -orient horizontal
ztk::class .app.body.pw add grow
set M [w frame .app.body.pw.main main]
set SIDE [w frame .app.body.pw.side side]
.app.body.pw add $M -weight 3

# The breadcrumb and the head of the view.
w frame $M.crumbs crumbs
w button $M.crumbs.back {icon ghost} -text "←" -command go_back
w button $M.crumbs.fwd {icon ghost} -text "→" -command go_fwd
ztk::tooltip $M.crumbs.back "Back (Backspace or Alt ←). Esc goes up one level."
ztk::tooltip $M.crumbs.fwd "Forward (Alt →)"
w frame $M.crumbs.path row
w frame $M.crumbs.grow grow
w entry $M.crumbs.filter filter -width 24
$M.crumbs.filter configure -placeholder "Filter  ( / )"
ztk::class $M.crumbs.filter add search
bind $M.crumbs.filter <KeyRelease> { if {"%K" ni {Up Down Return Escape Tab}} { set ::filter($::view) [%W get]; rebuild_view; render } }
w frame $M.content content

# ---- the views ----

# A list: a frame with a ring when it has the focus.
proc make_list {path name} {
    w frame $path list -takefocus 1
    bind $path <FocusIn> [list set ::focuslist $name]
    return $path
}

proc thead {path cols} {
    w frame $path thead
    set i 0
    foreach c $cols {
        lassign $c text width anchor cls
        set l [L $path.c$i $cls $text -width $width -anchor [expr {$anchor eq "" ? "w" : $anchor}]]
        if {$width eq 0} { $l configure -width 0; ztk::class $l add grow }
        incr i
    }
}

# Overview: the tree of the program.
set O [w frame $M.content.overview screen]
make_list $O.list overview
ztk::class $O.list add grow
thead $O.list.h {{"" 2} {NAME 20} {KIND 7} {STATE 5} {CU/S 7 e} {"TREND, 60 S" 15} {CPU 5 e} {"MEMORY / LIMIT" 22} {CAPABILITIES 0}}
L $O.list.prog {mono muted} "▾ app.tcl  pid 48211  ·  ztk 0.9 on ztcl 1.0  ·  3 levels deep"
$O.list.prog configure -padx 8 -pady 4
foreach id $model::order {
    set r [w frame $O.list.r$id tr]
    set depth [expr {$id eq "main" ? 0 : 1}]
    L $r.g {state idle} "○" -width 2
    L $r.name mono "[string repeat "   " $depth][expr {$depth ? "└ " : ""}][node_label $id]" -width 20
    L $r.kind kind [ninfo $id kind] -width 7
    L $r.st {mono muted} "" -width 5
    L $r.cu num "" -width 7 -anchor e
    w canvas $r.sp spark -width 110 -height 20 -highlightthickness 0 -borderwidth 0
    L $r.cpu num "" -width 5 -anchor e
    w canvas $r.mb spark -width 70 -height 10 -highlightthickness 0 -borderwidth 0
    L $r.mem {num muted} "" -width 11 -anchor w
    w frame $r.caps chips
    set caps [ninfo $id caps]
    if {$caps eq ""} { L $r.caps.none {chip none} "none" }
    foreach c $caps { L $r.caps.$c chip $c }
    clickable $r [list pick overview $id] [list drill overview $id]
    ztk::tooltip $r.sp "Compute units per second, last 60 samples (12 s)"
}
w frame $O.share card
w frame $O.share.h row
L $O.share.h.t section "WHERE THE COMPUTE UNITS GO, LAST 10 S"
w frame $O.share.h.g grow
L $O.share.h.n {mono muted} ""
w canvas $O.share.c spark -height 14 -width 400 -highlightthickness 0 -borderwidth 0
w frame $O.share.lg legend
foreach i {1 2 3 4 5 6} {
    w frame $O.share.lg.l$i lg
    w frame $O.share.lg.l$i.s [list swatch s$i] -width 10 -height 10
    L $O.share.lg.l$i.n mono ""
    L $O.share.lg.l$i.v muted ""
}

# Event loop.
set E [w frame $M.content.events screen]
w frame $E.stats stats
foreach {id cap} {due "Due now" pending "Pending events" idle "Idle callbacks" watches "File watches"} {
    w frame $E.stats.$id stat
    L $E.stats.$id.c section [string toupper $cap]
    L $E.stats.$id.v statv "-"
}
make_list $E.list events
ztk::class $E.list add grow
thead $E.list.h {{KIND 6} {ID 10} {DUE 9 e} {"LAST RUN" 9 e} {SCRIPT 0}}
set ::timers {
    after#14 {kind after period 16 script ::ui::tick proc ::ui::tick last 0.4}
    after#15 {kind after period 1000 script ::app::autosave proc ::app::autosave last 3.2}
    after#16 {kind after period 250 script {::net::poll sock5} proc ::net::poll last 1.1}
    sock5r   {kind file period 0 script {::net::onRead sock5} proc ::net::onRead last 2.1}
    sock7r   {kind file period 0 script {::rpc::accept sock7} proc ::app::onKey last 0.3}
    idle#3   {kind idle period 0 script {::ui::render .main.list} proc ::ui::render last 4.9}
}
foreach id [dict keys $::timers] {
    set r [w frame $E.list.r[string map {# _} $id] tr]
    L $r.kind kind [dict get $::timers $id kind] -width 6
    L $r.id mono $id -width 10
    L $r.due num "" -width 9 -anchor e
    L $r.last num "" -width 9 -anchor e
    L $r.script mono [dict get $::timers $id script]
    clickable $r [list pick events $id] [list drill events $id]
}
w frame $E.cards cards
w frame $E.cards.h card
L $E.cards.h.t section "CALLBACK TIME, ALL CALLBACKS"
w canvas $E.cards.h.c spark -height 84 -width 300 -highlightthickness 0 -borderwidth 0
w frame $E.cards.s card
L $E.cards.s.t section "SLOWEST CALLBACKS, LAST 60 S"
foreach i {0 1 2 3} {
    w frame $E.cards.s.r$i row
    L $E.cards.s.r$i.n mono "" -width 22
    w canvas $E.cards.s.r$i.b spark -height 10 -width 80 -highlightthickness 0 -borderwidth 0
    ztk::class $E.cards.s.r$i.b add grow
    L $E.cards.s.r$i.v num "" -width 7 -anchor e
}

# Network.
set N [w frame $M.content.network screen]
w frame $N.top cards
w frame $N.top.rate card
w frame $N.top.rate.h row
L $N.top.rate.h.t section "BYTES PER SECOND, LAST 30 S"
w canvas $N.top.rate.c spark -height 84 -width 300 -highlightthickness 0 -borderwidth 0
make_list $N.list network
ztk::class $N.list add grow
thead $N.list.h {{"" 2} {CHAN 6} {PEER 22} {RULE 0} {TLS 7} {IN 9 e} {OUT 9 e} {"RATE IN" 11}}
foreach c $model::connorder {
    set r [w frame $N.list.r$c tr]
    L $r.g {state open} "●" -width 2
    L $r.id mono $c -width 6
    w frame $r.peer col
    L $r.peer.h mono [cinfo $c host] -width 22
    L $r.peer.a {mono muted} [cinfo $c peer] -width 22
    L $r.rule {chip rule} [cinfo $c rule]
    w frame $r.g2 grow
    L $r.tls [expr {[cinfo $c tls] eq "-" ? "chip none" : "chip tls"}] [expr {[cinfo $c tls] eq "-" ? "plain" : [cinfo $c tls]}] -width 7
    L $r.in num "" -width 9 -anchor e
    L $r.out num "" -width 9 -anchor e
    w canvas $r.sp spark -width 80 -height 20 -highlightthickness 0 -borderwidth 0
    clickable $r [list pick network $c] [list drill network $c]
}
w frame $N.top.dns card
w frame $N.top.dns.h row
L $N.top.dns.h.t section "LOOKUPS AND POLICY"
w frame $N.top.dns.h.g grow
L $N.top.dns.h.p {chip rule} "loopback + 2 rules"
ztk::tooltip $N.top.dns.h.p "The network policy: loopback, plus allow 10.0.0.0/8:443 and allow 10.0.0.7:80"
set i 0
foreach d $model::dns {
    lassign $d host addr ms res
    set r [w frame $N.top.dns.r$i row]
    L $r.st [list state [expr {$res eq "ok" ? "open" : "denied"}]] [expr {$res eq "ok" ? "✓" : "×"}] -width 2
    L $r.h mono $host -width 18
    L $r.a {mono muted} [expr {$res eq "ok" ? "→ $addr  $ms ms" : "denied: no rule"}]
    incr i
}
w frame $N.top.dns.x row
L $N.top.dns.x.k kind "exec"
L $N.top.dns.x.t {mono muted} "pid 48302 git status  exit 0"

# Memory.
set Y [w frame $M.content.memory screen]
w frame $Y.kinds card
w frame $Y.kinds.h row
L $Y.kinds.h.t section "LIVE BYTES BY KIND, ALL INTERPRETERS"
w frame $Y.kinds.h.g grow
L $Y.kinds.h.n {mono strong} ""
w canvas $Y.kinds.c spark -height 18 -width 400 -highlightthickness 0 -borderwidth 0
w frame $Y.kinds.lg legend
set i 1
foreach k $model::kinds {
    w frame $Y.kinds.lg.$k lg
    w frame $Y.kinds.lg.$k.s [list swatch s$i] -width 10 -height 10
    L $Y.kinds.lg.$k.n muted $k
    L $Y.kinds.lg.$k.v {mono} ""
    incr i
}
make_list $Y.list memory
thead $Y.list.h {{INTERP 18} {USED 8 e} {PEAK 8 e} {"OF LIMIT" 14} {LIMIT 8 e} {"JIT CODE" 8 e} {"GC RUNS" 7 e} {"FREED/S" 0 e}}
foreach id $model::order {
    set r [w frame $Y.list.r$id tr]
    L $r.n mono [node_label $id] -width 18
    L $r.used num "" -width 8 -anchor e
    L $r.peak num "" -width 8 -anchor e
    w canvas $r.mb spark -width 100 -height 10 -highlightthickness 0 -borderwidth 0
    L $r.lim {num muted} "[ninfo $id limit] MiB" -width 8 -anchor e
    L $r.jit num "" -width 8 -anchor e
    L $r.gc num "" -width 7 -anchor e
    L $r.fr num "" -anchor e
    ztk::class $r.fr add grow
    clickable $r [list pick memory $id] [list drill memory $id]
}
w frame $Y.gc card
w frame $Y.gc.h row
L $Y.gc.h.t section "HEAP IN USE AND COLLECTIONS, LAST 30 S"
w frame $Y.gc.h.g grow
L $Y.gc.h.n {mono muted} ""
w canvas $Y.gc.c spark -height 80 -width 400 -highlightthickness 0 -borderwidth 0
ztk::tooltip $Y.gc.c "The line is the heap of all interpreters. Each orange tick is one collection."

# Frames.
set F [w frame $M.content.frames screen]
w frame $F.chart card
w frame $F.chart.h row
L $F.chart.h.t section "FRAME TIME BY STAGE, LAST 60 FRAMES"
w frame $F.chart.h.g grow
w frame $F.chart.h.lg legend
set i 1
foreach st {events style layout paint render} {
    w frame $F.chart.h.lg.$st lg
    w frame $F.chart.h.lg.$st.s [list swatch s$i] -width 10 -height 10
    L $F.chart.h.lg.$st.n muted $st
    incr i
}
w canvas $F.chart.c spark -height 120 -width 400 -highlightthickness 0 -borderwidth 0 -takefocus 0
make_list $F.cards frames
ztk::class $F.cards remove list
ztk::class $F.cards add cards
w frame $F.cards.f card
L $F.cards.f.t section "SELECTED FRAME"
L $F.cards.f.n {mono strong} ""
foreach st {events style layout paint render total} {
    w frame $F.cards.f.$st row
    L $F.cards.f.$st.n muted $st -width 8
    w frame $F.cards.f.$st.g grow
    L $F.cards.f.$st.v num "" -width 8 -anchor e
}
L $F.cards.f.x {mono muted} "vulkan  ·  GPU 34 MiB  ·  312 draws"
w frame $F.cards.w card
L $F.cards.w.t section "WIDGET TREE, DIRTY IN THIS FRAME"
ttk::treeview $F.cards.w.tree -columns {n} -show tree -height 7 -selectmode browse
$F.cards.w.tree column #0 -width 200
$F.cards.w.tree column n -width 50 -anchor e
set parents {}
foreach wd $model::widgets {
    lassign $wd depth path cls count
    set parent [expr {$depth == 0 ? "" : [lindex $parents $depth-1]}]
    set id [$F.cards.w.tree insert $parent end -text "$path  $cls" -values [list [fmt::si $count]] -open 1]
    set parents [lreplace [concat $parents {} {} {}] $depth $depth $id]
    if {$path eq ".main.list"} { $F.cards.w.tree selection set $id }
}
w frame $F.cards.p card
L $F.cards.p.t section "FRAME"
w canvas $F.cards.p.c spark -width 150 -height 100 -highlightthickness 0 -borderwidth 0
L $F.cards.p.n {mono muted} "dirty: .main.list"
bind $F.chart.c <Button-1> { frame_click %x }

# The detail pane: a node, a proc, or a connection.
proc pane_head {p} {
    w frame $p.head panehead
    L $p.head.g {state busy} "●"
    L $p.head.t h2 ""
    L $p.head.k kind ""
    w frame $p.head.grow grow
    w button $p.head.x {icon ghost} -text "×" -command close_pane
    ztk::tooltip $p.head.x "Close the pane (Esc)"
}
proc stat_row {p ids} {
    w frame $p.stats stats
    foreach {id cap} $ids {
        w frame $p.stats.$id stat
        L $p.stats.$id.c section [string toupper $cap]
        L $p.stats.$id.v statv "-"
    }
}

set T [w frame $SIDE.thread col]
pane_head $T
w frame $T.meta chips
stat_row $T {cu "CU/s" cpu CPU mem Memory jit "JIT"}
w canvas $T.sp spark -height 44 -width 300 -highlightthickness 0 -borderwidth 0
L $T.st section "STACK, INNERMOST FIRST"
w frame $T.stack col
make_list $T.hot side
L $T.hot.t section "  HOT PROCS, LAST 10 S"

set P [w frame $SIDE.proc col]
pane_head $P
stat_row $P {share "Share" calls Calls last "Last run" exits "JIT exits"}
L $P.st section "SCRIPT, RUNNING LINE MARKED"
text $P.src -height 10 -width 40 -wrap none -takefocus 0 -highlightthickness 0 -cursor arrow
ztk::class $P.src add source
make_list $P.conns side
L $P.conns.t section "  SOCKETS OF THIS THREAD"

set C [w frame $SIDE.conn col]
pane_head $C
w frame $C.meta chips
stat_row $C {in "In" out "Out" rate "Rate in"}
L $C.tt section "CONNECTION TIMES"
w canvas $C.wf spark -height 14 -width 300 -highlightthickness 0 -borderwidth 0
L $C.wfl {mono muted} "dns 2  ·  connect 4  ·  tls 11  ·  first byte 41 ms"
ttk::notebook $C.nb
foreach tab {req resp body} label {Request Response Body} {
    text $C.nb.$tab -height 8 -width 40 -wrap none -takefocus 0 -highlightthickness 0 -borderwidth 0
    ztk::class $C.nb.$tab add headers
    $C.nb add $C.nb.$tab -text $label
}
w frame $C.act row
w button $C.act.curl primary -text "Copy as curl" -command copy_curl
w button $C.act.json {} -text "Copy as JSON" -command copy_json
w frame $C.act.g grow
L $C.act.msg {mono muted} ""
L $C.note faint "The panel masks the values of Authorization, Cookie, Set-Cookie, and Proxy-Authorization."
$C.note configure -wraplength 320 -justify left
ztk::tooltip $C.act.curl "Copy the request as a curl command, with the masked values (C)"

# The disconnected state: a card over the main pane.
w frame .discon banner
w frame .discon.h row
L .discon.h.g {pill disconnected} "× Disconnected"
L .discon.h.t h2 "The connection to app.tcl closed"
L .discon.b muted "The program (pid 48211) exited with code 0 at 12:05:02. The panel shows the last data that it sent. Nothing updates until you reconnect."
.discon.b configure -wraplength 380 -justify left
w frame .discon.a row
w button .discon.a.r primary -text "↻  Reconnect" -command {set_mode live}
w button .discon.a.o {} -text "Open recording…" -command {}
w frame .discon.a.g grow
L .discon.a.k {mono muted} "socket observe-48211.sock"

# The timeline and the log.
w frame .app.tl timeline
w frame .app.tl.h row
w button .app.tl.h.p icon -text "‖" -command toggle_pause -width 2
L .app.tl.h.time {mono strong} ""
L .app.tl.h.state {pill live} "LIVE"
w frame .app.tl.h.g grow
L .app.tl.h.k1 key "\["
L .app.tl.h.k2 key "\]"
L .app.tl.h.kt faint "step"
L .app.tl.h.k3 key "P"
L .app.tl.h.kp faint "pause"
w button .app.tl.h.live ghost -text "Go live  →" -command go_live
w canvas .app.tl.c spark -height 34 -width 600 -highlightthickness 0 -borderwidth 0 -cursor hand2
ztk::tooltip .app.tl.c "Click or drag to scrub back. The red line is the time of the view."
bind .app.tl.c <Button-1> { scrub_to %x }
bind .app.tl.c <B1-Motion> { scrub_to %x }
w frame .app.tl.log col
foreach i {0 1} {
    set r [w frame .app.tl.log.r$i logrow]
    L $r.t {mono muted} "" -width 12
    L $r.l loglevel "" -width 5
    L $r.n kind "" -width 8
    L $r.x mono ""
}

# The designed empty states: a card over the list of a view. The cards
# are children of the toplevel, so place puts them over a list with no
# change of the layout of the list.
proc empty_card {name glyph title hint} {
    set e [w frame .empty_$name empty]
    L $e.g emptyglyph $glyph
    L $e.t h2 $title
    L $e.h muted $hint
    $e.h configure -wraplength 360 -justify center
}
empty_card overview "○" "One interpreter, no threads" "Threads, isolates, and guests show here when the program starts one."
empty_card events "◇" "The event loop is idle" "No timer, idle callback, or file event. after, fileevent, and vwait add them."
empty_card network "→" "No sockets yet" "Sockets show here when the program opens one. The policy is loopback only."
empty_card dns "→" "No name lookups" "A lookup shows here with its address and the rule that allows it."
empty_card frames "□" "No ztk window" "This program has no window yet. The frames show here after the first draw."
proc empty_show {name on target y} {
    if {$on} {
        place .empty_$name -in $target -x 4 -y $y -relwidth 1 -width -8 -relheight 1 -height [expr {-$y - 4}]
        raise .empty_$name
    } else {
        place forget .empty_$name
    }
}

# ---- rendering ----

# Shows one view and hides the others.
proc show_view {} {
    foreach v $::views {
        pack forget .app.body.pw.main.content.$v
        ztk::class .app.body.nav.$v remove selected
    }
    foreach e {overview events network dns frames} { place forget .empty_$e }
    pack .app.body.pw.main.content.$::view -fill both -expand 1
    ztk::class .app.body.nav.$::view add selected
    set M .app.body.pw.main
    $M.crumbs.filter delete 0 end
    $M.crumbs.filter insert 0 $::filter($::view)
    $M.crumbs.filter configure -placeholder [dict get {
        overview "Filter threads  ( / )" events "Filter timers and scripts  ( / )"
        network "Filter sockets and hosts  ( / )" memory "Filter interpreters  ( / )" frames "Filter widgets  ( / )"} $::view]
    rebuild_view
}

proc matches {view text} {
    set f [string trim $::filter($view)]
    expr {$f eq "" || [string match -nocase *$f* $text]}
}

# Puts the rows of the view that pass the filter in their order.
proc rebuild_view {} {
    set s [snap]
    set M .app.body.pw.main.content
    switch $::view {
        overview {
            set ids {}
            foreach id $model::order {
                set r $M.overview.list.r$id
                if {$id in [visible_nodes] && [matches overview "$id [ninfo $id name] [ninfo $id kind] [ninfo $id caps]"]} {
                    lappend ids $id
                    flex $r -order [llength $ids]
                } else { flex forget $r }
            }
            empty_show overview [expr {$::mode eq "empty"}] $M.overview.list 84
            set ::rows(overview) $ids
        }
        events {
            set ids {}
            foreach id [dict keys $::timers] {
                set r $M.events.list.r[string map {# _} $id]
                if {$::mode ne "empty" && [matches events "$id [dict get $::timers $id script]"]} {
                    lappend ids $id
                    flex $r -order [llength $ids]
                } else { flex forget $r }
            }
            empty_show events [expr {$::mode eq "empty"}] $M.events.list 30
            set ::rows(events) $ids
        }
        network {
            set ids {}
            set open [visible_conns $s]
            foreach c $model::connorder {
                set r $M.network.list.r$c
                if {$::mode ne "empty" && [matches network "$c [cinfo $c host] [cinfo $c peer] [cinfo $c rule]"]} {
                    lappend ids $c
                    flex $r -order [llength $ids]
                } else { flex forget $r }
            }
            empty_show network [expr {$::mode eq "empty"}] $M.network.list 30
            empty_show dns [expr {$::mode eq "empty"}] $M.network.top.dns 26
            set ::rows(network) $ids
        }
        memory {
            set ids {}
            foreach id $model::order {
                set r $M.memory.list.r$id
                if {$id in [visible_nodes] && [matches memory "$id [ninfo $id name]"]} {
                    lappend ids $id
                    flex $r -order [llength $ids]
                } else { flex forget $r }
            }
            set ::rows(memory) $ids
        }
        frames {
            empty_show frames [expr {$::mode eq "empty"}] $M.frames 0
            set ::rows(frames) [lmap i [lsearch -all [lrepeat 60 x] x] {set i}]
        }
    }
    if {$::view ne "frames" && [llength $::rows($::view)] && $::sel($::view) ni $::rows($::view)} {
        set ::sel($::view) [lindex $::rows($::view) 0]
    }
    mark_selection $::view
}

proc rowpath {view id} {
    set M .app.body.pw.main.content
    switch $view {
        overview { return $M.overview.list.r$id }
        events { return $M.events.list.r[string map {# _} $id] }
        network { return $M.network.list.r$id }
        memory { return $M.memory.list.r$id }
        side { return [side_row $id] }
    }
    return ""
}

proc mark_selection {view} {
    if {$view eq "frames"} { render_frames [snap]; return }
    foreach id $::rows($view) {
        set p [rowpath $view $id]
        if {$p ne "" && [winfo exists $p]} {
            if {$id eq $::sel($view)} { ztk::class $p add selected } else { ztk::class $p remove selected }
        }
    }
}

# Draws the values of the snapshot into the widgets that show them.
proc render {} {
    set s [snap]
    render_summary $s
    render_[set ::view] $s
    render_side $s
    render_timeline $s
    render_nav $s
}

proc redraw {} {
    if {![winfo exists .app.body]} return
    render
}

proc sum_cu {s} {
    set t 0
    foreach id [visible_nodes] { incr t [lindex [node_of $s $id] 1] }
    return $t
}
proc sum_mem {s} {
    set t 0.0
    foreach id [visible_nodes] { set t [expr {$t + [lindex [node_of $s $id] 2]}] }
    return $t
}

proc render_summary {s} {
    set S .app.sum
    set busy 0
    set wait 0
    foreach id [visible_nodes] {
        set st [lindex [node_of $s $id] 0]
        if {$st in {busy run}} { incr busy }
        if {$st eq "wait"} { incr wait }
    }
    $S.nodes.r.v configure -text [llength [visible_nodes]]
    $S.nodes.sub configure -text "$busy busy  ·  $wait waiting"
    set cu [sum_cu $s]
    $S.cu.r.v configure -text [fmt::si $cu]
    $S.cu.sub configure -text "cu/s  ·  limit none"
    chart::spark $S.cu.r.c [model::series $::back 40 {s {
        set t 0; foreach id [visible_nodes] { incr t [lindex [dict get $s nodes $id] 1] }; set t }}] -area 1
    set lim 0
    foreach id [visible_nodes] { incr lim [ninfo $id limit] }
    $S.mem.r.v configure -text "[format %.0f [sum_mem $s]] MiB"
    $S.mem.sub configure -text "of $lim MiB in limits"
    set rin 0
    set rout 0
    set open [visible_conns $s]
    foreach c $open { lassign [conn_of $s $c] - - - ri ro; incr rin $ri; incr rout $ro }
    $S.net.r.v configure -text [fmt::rate $rin]
    $S.net.sub configure -text "out [fmt::rate $rout]  ·  [llength $open] open"
    chart::spark $S.net.r.c [model::series $::back 40 {s {
        set t 0; dict for {c v} [dict get $s conns] { incr t [lindex $v 3] }; set t }}] -color s3 -area 1
    if {$::mode eq "empty"} {
        $S.net.r.v configure -text "↓ 0 B/s"
        $S.net.sub configure -text "no sockets"
        $S.net.r.c delete chart
    }
    $S.ev.r.v configure -text "[dict get $s due] due"
    $S.ev.sub configure -text "[dict get $s pending] pending  ·  6 sources"
    if {$::mode eq "empty"} {
        $S.ev.r.v configure -text "idle"
        $S.ev.sub configure -text "no timers"
        $S.fr.r.v configure -text "-"
        $S.fr.sub configure -text "no window"
    } else {
        lassign [frame_p99 $s] p99 slow
        $S.fr.r.v configure -text "[format %.1f $p99] ms"
        $S.fr.sub configure -text "p99  ·  $slow slow of 60"
    }
}

proc frames_of {} {
    model::series $::back 60 {s { lrange [dict get $s frame] 1 end }}
}
proc frame_p99 {s} {
    set tot [lsort -real [lmap f [frames_of] { tcl::mathop::+ {*}$f }]]
    set slow 0
    foreach t $tot { if {$t > 16.6} { incr slow } }
    list [lindex $tot [expr {int(ceil(0.99 * [llength $tot])) - 1}]] $slow
}

proc render_nav {s} {
    set N .app.body.nav
    $N.overview.c configure -text [llength [visible_nodes]]
    $N.events.c configure -text [expr {$::mode eq "empty" ? 0 : [dict size $::timers]}]
    $N.network.c configure -text [llength [visible_conns $s]]
    $N.memory.c configure -text "[format %.0f [sum_mem $s]]M"
    $N.frames.c configure -text [expr {$::mode eq "empty" ? "-" : [lindex [frame_p99 $s] 1]}]
}

proc render_overview {s} {
    set O .app.body.pw.main.content.overview
    foreach id [visible_nodes] {
        set r $O.list.r$id
        lassign [node_of $s $id] st cu mem
        $r.g configure -text [state_glyph $st]
        ztk::class $r.g set state $st
        $r.st configure -text $st
        $r.cu configure -text [fmt::si $cu]
        $r.cpu configure -text "[expr {min(99, int($cu / 40000.0))}]%"
        set lim [ninfo $id limit]
        set frac [expr {$mem / $lim}]
        chart::meter $r.mb $frac [expr {$frac > 0.8 ? "bad" : $frac > 0.6 ? "warn" : ""}]
        $r.mem configure -text "[format %.0f $mem]/$lim MiB"
        set hist [model::series $::back 60 [list s "lindex \[dict get \$s nodes $id\] 1"]]
        chart::spark $r.sp $hist -color [expr {$st eq "wait" ? "block" : $st eq "idle" ? "faint" : "accent"}]
    }
    # The share of each proc in the compute units: the hot procs of the
    # busy nodes.
    set segs {}
    set total [sum_cu $s]
    set i 1
    foreach {p share} [hot_shares $s] {
        lappend segs [list $share s$i]
        incr i
    }
    chart::stack $O.share.c $segs
    set i 1
    foreach {p share} [hot_shares $s] {
        $O.share.lg.l$i.n configure -text $p
        $O.share.lg.l$i.v configure -text "[expr {int(round($share * 100))}]%"
        incr i
    }
    $O.share.h.n configure -text "[fmt::si $total] cu/s"
}

# The six procs with the most compute units, and "other".
proc hot_shares {s} {
    set total [expr {max(1, [sum_cu $s])}]
    set all {}
    foreach {p d} $model::procs {
        set n [dict get $d node]
        if {$n ni [visible_nodes]} continue
        set cu [lindex [node_of $s $n] 1]
        lappend all [list $p [expr {$cu * [dict get $d share] / double($total)}]]
    }
    set all [lsort -real -decreasing -index 1 $all]
    set out {}
    set rest 1.0
    foreach a [lrange $all 0 4] {
        lappend out {*}$a
        set rest [expr {$rest - [lindex $a 1]}]
    }
    lappend out other [expr {max(0.0, $rest)}]
    return $out
}

proc render_events {s} {
    set E .app.body.pw.main.content.events
    set empty [expr {$::mode eq "empty"}]
    $E.stats.due.v configure -text [expr {$empty ? 0 : [dict get $s due]}]
    $E.stats.pending.v configure -text [expr {$empty ? 0 : [dict get $s pending]}]
    $E.stats.idle.v configure -text [expr {$empty ? 0 : 1}]
    $E.stats.watches.v configure -text [expr {$empty ? 0 : 2}]
    set t [dict get $s t]
    dict for {id d} $::timers {
        set r $E.list.r[string map {# _} $id]
        set per [dict get $d period]
        set due [expr {$per > 0 ? "+[expr {$per - ($t % $per)}] ms" : [dict get $d kind] eq "idle" ? "idle" : "ready"}]
        $r.due configure -text $due
        $r.last configure -text "[dict get $d last] ms"
    }
    set labels {<0.1 0.5 1 2 5 10 >10}
    chart::hist $E.cards.h.c [expr {$empty ? {0 0 0 0 0 0 0} : [dict get $s hist]}] $labels
    set slow {{::net::onRead 9.8} {::ui::render 4.9} {::app::autosave 3.2} {::ui::tick 1.3}}
    set i 0
    foreach x $slow {
        lassign $x p ms
        $E.cards.s.r$i.n configure -text [expr {$empty ? "" : $p}]
        $E.cards.s.r$i.v configure -text [expr {$empty ? "" : "$ms ms"}]
        chart::meter $E.cards.s.r$i.b [expr {$empty ? 0 : $ms / 10.0}] [expr {$ms > 5 ? "warn" : ""}]
        incr i
    }
}

proc render_network {s} {
    set N .app.body.pw.main.content.network
    set open [visible_conns $s]
    foreach c $model::connorder {
        set r $N.list.r$c
        lassign [conn_of $s $c] isopen in out rin rout
        set st [expr {$isopen ? "open" : "closed"}]
        $r.g configure -text [state_glyph $st]
        ztk::class $r.g set state $st
        if {$isopen} { ztk::class $r remove dim } else { ztk::class $r add dim }
        $r.in configure -text [fmt::bytes $in]
        $r.out configure -text [fmt::bytes $out]
        chart::spark $r.sp [model::series $::back 40 [list s "lindex \[dict get \$s conns $c\] 3"]] -color s3 -dot $isopen
    }
    set ins [model::series $::back 150 {s { set t 0; dict for {c v} [dict get $s conns] { incr t [lindex $v 3] }; set t }}]
    set outs [model::series $::back 150 {s { set t 0; dict for {c v} [dict get $s conns] { incr t [lindex $v 4] }; set t }}]
    if {$::mode eq "empty"} { set ins [lrepeat 150 0]; set outs $ins }
    chart::lines $N.top.rate.c [list [list s3 $ins "in"] [list s2 $outs "out"]] -fmt {fmt::rate} -area 1 -right 72
}

proc render_memory {s} {
    set Y .app.body.pw.main.content.memory
    set kinds [dict get $s kinds]
    if {$::mode eq "empty"} { set kinds [lmap k $kinds { expr {$k * 0.18}}] }
    set segs {}
    set i 1
    set total 0.0
    foreach k $model::kinds v $kinds {
        lappend segs [list $v s$i]
        $Y.kinds.lg.$k.v configure -text "[format %.0f $v] MiB"
        set total [expr {$total + $v}]
        incr i
    }
    chart::stack $Y.kinds.c $segs
    $Y.kinds.h.n configure -text "[format %.0f $total] MiB"
    foreach id [visible_nodes] {
        set r $Y.list.r$id
        set mem [lindex [node_of $s $id] 2]
        set lim [ninfo $id limit]
        set peak [tcl::mathfunc::max {*}[model::series $::back 150 [list s "lindex \[dict get \$s nodes $id\] 2"]]]
        $r.used configure -text "[format %.1f $mem] M"
        $r.peak configure -text "[format %.1f $peak] M"
        set frac [expr {$mem / $lim}]
        chart::meter $r.mb $frac [expr {$frac > 0.8 ? "bad" : $frac > 0.6 ? "warn" : ""}]
        set jit [expr {[ninfo $id kind] eq "interp" && $id ne "main" ? 0 : $lim * 0.006}]
        $r.jit configure -text "[format %.1f $jit] M"
        $r.gc configure -text [expr {([dict get $s gcruns] * [string length $id]) % 97 + 12}]
        $r.fr configure -text "[format %.1f [expr {[lindex [node_of $s $id] 1] / 4e5}]] MiB"
    }
    set heap [model::series $::back 150 {s { set t 0.0; dict for {n v} [dict get $s nodes] { set t [expr {$t + [lindex $v 2]}] }; set t }}]
    set t0 [dict get [model::at [expr {min([model::count] - 1, $::back + 149)}]] t]
    set t1 [dict get $s t]
    set marks {}
    set n 0
    foreach g $model::gcs {
        set gt [lindex $g 0]
        if {$gt >= $t0 && $gt <= $t1} { lappend marks [expr {($gt - $t0) / $model::step}]; incr n }
    }
    chart::lines $Y.gc.c [list [list s1 $heap "heap"]] -fmt {apply {v {format "%.0f MiB" $v}}} -marks $marks -area 1 -right 64 -legend 0
    $Y.gc.h.n configure -text "$n collections  ·  p50 pause 0.4 ms  ·  p99 1.3 ms"
}

proc render_frames {s} {
    set F .app.body.pw.main.content.frames
    if {$::mode eq "empty"} return
    set rows [frames_of]
    set sel $::sel(frames)
    if {$sel >= [llength $rows]} { set sel [expr {[llength $rows] - 1}] }
    chart::columns $F.chart.c $rows {s1 s2 s3 s4 s5} 16.6 $sel
    set f [lindex $rows $sel]
    set num [expr {[lindex [dict get $s frame] 0] - (59 - $sel)}]
    $F.cards.f.n configure -text "frame [fmt::grp $num]"
    foreach st {events style layout paint render} v $f {
        $F.cards.f.$st.v configure -text [format "%.2f ms" $v]
    }
    $F.cards.f.total.v configure -text [format "%.2f ms" [tcl::mathop::+ {*}$f]]
    set dirty [expr {[lindex $f 2] > 5}]
    chart::thumb $F.cards.p.c $dirty
    $F.cards.p.n configure -text [expr {$dirty ? "dirty: .main.list (layout)" : "dirty: .main.chart"}]
}
proc fmt::grp {n} {
    regsub -all {(\d)(?=(\d{3})+$)} $n {\1,} n
    return $n
}

proc frame_click {x} {
    set c .app.body.pw.main.content.frames.chart.c
    set w [winfo width $c]
    set i [expr {int(($x - 4) / (($w - 56) / 60.0))}]
    set ::sel(frames) [expr {max(0, min(59, $i))}]
    focus .app.body.pw.main.content.frames.cards
    render_frames [snap]
}

# ---- the detail pane ----

proc pane_kind {} {
    set last [lindex $::route end]
    lindex $last 0
}

proc open_pane {} {
    set SIDE .app.body.pw.side
    set kind [pane_kind]
    set panes [.app.body.pw panes]
    if {$kind eq "view"} {
        if {$SIDE in $panes} { .app.body.pw forget $SIDE }
        return
    }
    foreach k {thread proc conn} { pack forget $SIDE.$k }
    pack $SIDE.$kind -fill both -expand 1
    if {$SIDE ni $panes} {
        .app.body.pw add $SIDE -weight 2
        update idletasks
        set w [winfo width .app.body.pw]
        if {$w > 100} { .app.body.pw sashpos 0 [expr {int($w * 0.56)}] }
    }
    build_pane $kind [lindex $::route end 1]
}

proc close_pane {} {
    set r [lindex $::route 0]
    go_route [list $r]
}

proc side_row {id} {
    set SIDE .app.body.pw.side
    switch [pane_kind] {
        thread { return $SIDE.thread.hot.r[string map {: _} $id] }
        proc { return $SIDE.proc.conns.r$id }
    }
    return ""
}

proc source_tags {t} {
    $t tag configure run -background [chart::color accent-soft] -foreground [chart::color fg]
    $t tag configure gut -foreground [chart::color faint]
    $t tag configure mark -foreground [chart::color cursor]
}
proc header_tags {} {
    foreach tab {req resp body} {
        set t .app.body.pw.side.conn.nb.$tab
        $t tag configure name -foreground [chart::color muted]
        $t tag configure masked -foreground [chart::color warn]
        $t tag configure line -foreground [chart::color accent]
    }
}

# Fills the pane for a node, a proc, or a connection. The live values
# come from render_side.
proc build_pane {kind id} {
    set SIDE .app.body.pw.side
    switch $kind {
        thread {
            set T $SIDE.thread
            $T.head.t configure -text [ninfo $id title]
            $T.head.k configure -text [ninfo $id kind]
            foreach c [winfo children $T.meta] { destroy $c }
            L $T.meta.iso chip "isolation [ninfo $id isolation]"
            L $T.meta.lim chip "limit [ninfo $id limit] MiB"
            foreach c [ninfo $id caps] { L $T.meta.c$c chip $c }
            if {[ninfo $id caps] eq ""} { L $T.meta.none {chip none} "no capabilities" }
            foreach c [winfo children $T.stack] { destroy $c }
            set i 0
            foreach p [dict get $model::stacks $id] {
                set r [w frame $T.stack.r$i row]
                L $r.i {mono muted} "#$i" -width 3
                L $r.p mono $p -width 20
                L $r.l {mono muted} "line [lindex [dict get $model::hotlines $p] 0]"
                w frame $r.g grow
                L $r.t [list tier [pinfo $p tier]] [tier_text [pinfo $p tier]]
                clickable $r [list drill_proc $p]
                incr i
            }
            foreach c [winfo children $T.hot] { if {$c ne "$T.hot.t"} { destroy $c } }
            set ids {}
            foreach {p d} $model::procs {
                if {[dict get $d node] ne $id} continue
                lappend ids $p
                set r [w frame $T.hot.r[string map {: _} $p] tr]
                L $r.p mono $p -width 18
                w canvas $r.b spark -width 90 -height 10 -highlightthickness 0 -borderwidth 0
                ztk::class $r.b add grow
                L $r.v num "" -width 5 -anchor e
                L $r.t [list tier [dict get $d tier]] [tier_text [dict get $d tier]] -width 6
                clickable $r [list pick side $p] [list drill_proc $p]
            }
            set ::rows(side) $ids
            set ::sel(side) [lindex $ids 0]
        }
        proc {
            set P $SIDE.proc
            $P.head.t configure -text $id
            $P.head.k configure -text "[pinfo $id file]:[pinfo $id def]"
            $P.head.g configure -text "ƒ"
            ztk::class $P.head.g set state run
            foreach c [winfo children $P.conns] { if {$c ne "$P.conns.t"} { destroy $c } }
            set node [pinfo $id node]
            set ids {}
            foreach c $model::connorder {
                if {[cinfo $c node] ne $node} continue
                lappend ids $c
                set r [w frame $P.conns.r$c tr]
                L $r.g {state open} "●" -width 2
                L $r.id mono $c -width 7
                L $r.h mono [cinfo $c host]
                w frame $r.gr grow
                L $r.in num "" -width 9 -anchor e
                clickable $r [list pick side $c] [list drill_conn $c]
            }
            if {![llength $ids]} {
                L $P.conns.none muted "    No socket in [node_label $node]."
            }
            set ::rows(side) $ids
            set ::sel(side) [lindex $ids 0]
        }
        conn {
            set C $SIDE.conn
            $C.head.t configure -text "$id  [cinfo $id host]"
            $C.head.k configure -text [cinfo $id proto]
            foreach c [winfo children $C.meta] { destroy $c }
            L $C.meta.peer chip "[cinfo $id local] → [cinfo $id peer]"
            L $C.meta.rule {chip rule} [cinfo $id rule]
            L $C.meta.tls [expr {[cinfo $id tls] eq "-" ? "chip none" : "chip tls"}] [expr {[cinfo $id tls] eq "-" ? "no TLS" : [cinfo $id tls]}]
            set tr [dict get $model::traffic $id]
            fill_headers $C.nb.req [list "[dict get $tr method] [dict get $tr url]"] [dict get $tr req]
            fill_headers $C.nb.resp [list "[dict get $tr status]  ·  [dict get $tr ms] ms"] [dict get $tr resp]
            $C.nb.body configure -state normal
            $C.nb.body delete 1.0 end
            $C.nb.body insert end [dict get $tr body]
            $C.nb.body configure -state disabled
            $C.act.msg configure -text ""
            set ::rows(side) {}
            set ::sel(side) ""
            chart::stack $C.wf {{2 s6} {4 s3} {11 s4} {24 s2}}
        }
    }
    mark_selection side
}

proc tier_text {t} { dict get {interp interp jit1 "jit 1" jit2 "jit 2"} $t }

proc secret {name} { expr {[string tolower $name] in {authorization cookie set-cookie proxy-authorization}} }
proc fill_headers {t first headers} {
    $t configure -state normal
    $t delete 1.0 end
    $t insert end "[lindex $first 0]\n" line
    foreach h $headers {
        lassign $h k v
        $t insert end "$k: " name
        if {[secret $k]} {
            set pre [expr {[llength $v] > 1 ? "[lindex $v 0] " : ""}]
            $t insert end "$pre•••••••• masked\n" masked
        } else {
            $t insert end "$v\n"
        }
    }
    $t configure -state disabled
}

proc render_side {s} {
    set SIDE .app.body.pw.side
    set kind [pane_kind]
    set id [lindex $::route end 1]
    switch $kind {
        thread {
            set T $SIDE.thread
            lassign [node_of $s $id] st cu mem line
            $T.head.g configure -text [state_glyph $st]
            ztk::class $T.head.g set state $st
            $T.stats.cu.v configure -text [fmt::si $cu]
            $T.stats.cpu.v configure -text "[expr {min(99, int($cu / 40000.0))}]%"
            $T.stats.mem.v configure -text "[format %.0f $mem]/[ninfo $id limit] M"
            $T.stats.jit.v configure -text [tier_text [pinfo [lindex [dict get $model::stacks $id] 0] tier]]
            chart::spark $T.sp [model::series $::back 60 [list s "lindex \[dict get \$s nodes $id\] 1"]] -color accent
            set max 0.0
            foreach p $::rows(side) { set max [expr {max($max, [pinfo $p share])}] }
            foreach p $::rows(side) {
                set r [side_row $p]
                set share [pinfo $p share]
                set v [expr {$share * (0.9 + 0.2 * (($line + [string length $p]) % 3) / 2.0)}]
                $r.v configure -text "[expr {int(round(min(1.0, $v) * 100))}]%"
                chart::meter $r.b [expr {$v / max(0.01, $max)}] [expr {$p eq [lindex [dict get $model::stacks $id] 0] ? "" : "faint"}]
            }
        }
        proc {
            set P $SIDE.proc
            set node [pinfo $id node]
            lassign [node_of $s $node] st cu mem line
            set cus [expr {$cu * [pinfo $id share]}]
            $P.stats.share.v configure -text "[expr {int([pinfo $id share] * 100)}]%"
            $P.stats.calls.v configure -text [fmt::grp [expr {9120 + [dict get $s tick] * 7}]]
            $P.stats.last.v configure -text "[format %.1f [expr {0.1 + ($line % 3) * 0.1}]] ms"
            $P.stats.exits.v configure -text [expr {[pinfo $id tier] eq "jit2" ? 3 : 0}]
            show_source $P.src $id $line
            foreach c $::rows(side) {
                lassign [conn_of $s $c] isopen in
                [side_row $c].in configure -text [fmt::bytes $in]
                ztk::class [side_row $c].g set state [expr {$isopen ? "open" : "closed"}]
            }
        }
        conn {
            set C $SIDE.conn
            lassign [conn_of $s $id] isopen in out rin rout
            $C.stats.in.v configure -text [fmt::bytes $in]
            $C.stats.out.v configure -text [fmt::bytes $out]
            $C.stats.rate.v configure -text [fmt::rate $rin]
            $C.head.g configure -text [state_glyph [expr {$isopen ? "open" : "closed"}]]
            ztk::class $C.head.g set state [expr {$isopen ? "open" : "closed"}]
        }
    }
}

proc show_source {t p line} {
    if {[dict exists $model::sources $p]} {
        set lines [dict get $model::sources $p]
    } else {
        set lines [list "proc $p {args} \{" "    # [pinfo $p file], line [pinfo $p def]" "    ..." "\}"]
    }
    set hot [expr {[dict exists $model::hotlines $p] ? [dict get $model::hotlines $p] : {2}}]
    set run [lindex $hot [expr {$line % [llength $hot]}]]
    set key "$p $run [string length $lines]"
    if {[info exists ::srckey($t)] && $::srckey($t) eq $key} return
    set ::srckey($t) $key
    $t configure -state normal
    $t delete 1.0 end
    set n 0
    foreach l $lines {
        incr n
        set num [expr {[pinfo $p def] + $n - 1}]
        if {$n == $run} {
            $t insert end " ▶" mark [format "%4d  " $num] {gut run} "$l\n" run
        } else {
            $t insert end "  " gut [format "%4d  " $num] gut "$l\n"
        }
    }
    $t configure -state disabled
}

# ---- the timeline ----

proc render_timeline {s} {
    set n [expr {min(150, [model::count])}]
    set end [expr {[model::count] - 1}]
    # The view of the timeline ends at live, so the cursor moves back.
    set cu [model::series 0 $n {s { set t 0; foreach k [visible_nodes] { incr t [lindex [dict get $s nodes $k] 1] }; set t }}]
    set mem [model::series 0 $n {s { set t 0.0; foreach k [visible_nodes] { set t [expr {$t + [lindex [dict get $s nodes $k] 2]}] }; set t }}]
    set cu [normal $cu 0.05 0.9]
    set mem [normal $mem 0.2 0.75]
    set marks {}
    set t0 [dict get [model::at [expr {$n - 1}]] t]
    foreach e $model::log {
        if {[lindex $e 1] eq "warn" && [lindex $e 0] >= $t0} { lappend marks [expr {([lindex $e 0] - $t0) / $model::step}] }
    }
    set cursor [expr {$::back > 0 || $::mode eq "disconnected" ? $n - 1 - $::back : -1}]
    chart::lines .app.tl.c [list [list s1 $cu "compute" 1] [list s2 $mem "memory"]] -max 1 -grid 1 -fmt {apply {v {return ""}}} \
        -cursor $cursor -marks $marks -legend 0 -right 4
    set ::tl(n) $n
    .app.tl.h.time configure -text [model::clock [dict get $s t]]
    set live [model::clock [dict get [model::at 0] t]]
    if {$::mode eq "disconnected"} {
        .app.tl.h.state configure -text "× DISCONNECTED  ·  last data at [model::clock [dict get $s t]]"
        ztk::class .app.tl.h.state set pill disconnected
    } elseif {$::paused} {
        .app.tl.h.state configure -text [format "‖ PAUSED  ·  %.1f s behind live (%s)" [expr {$::back * $model::step / 1000.0}] $live]
        ztk::class .app.tl.h.state set pill paused
    } else {
        .app.tl.h.state configure -text "● LIVE"
        ztk::class .app.tl.h.state set pill live
    }
    # The log: the two newest lines up to the time of the view.
    set t [dict get $s t]
    set shown {}
    foreach e [lreverse $model::log] {
        if {[lindex $e 0] <= $t} { lappend shown $e }
        if {[llength $shown] == 2} break
    }
    if {$::mode eq "empty"} { set shown {} }
    foreach i {0 1} {
        set r .app.tl.log.r$i
        set e [lindex $shown $i]
        if {$e eq ""} {
            foreach c {t l n x} { $r.$c configure -text "" }
            ztk::class $r.n set ""
            if {$i == 0} { $r.x configure -text [expr {$::mode eq "empty" ? "No log lines yet." : ""}] }
            continue
        }
        ztk::class $r.n set kind
        lassign $e et lvl node text
        $r.t configure -text [model::clock $et]
        $r.l configure -text [string toupper $lvl]
        ztk::class $r.l set loglevel $lvl
        $r.n configure -text $node
        $r.x configure -text $text
    }
}

# Maps the values onto [LO, HI] by their own min and max.
proc normal {vals lo hi} {
    set a [tcl::mathfunc::min {*}$vals]
    set b [tcl::mathfunc::max {*}$vals]
    set d [expr {max(1e-9, $b - $a)}]
    lmap v $vals { expr {$lo + ($hi - $lo) * ($v - $a) / $d} }
}

proc scrub_to {x} {
    set c .app.tl.c
    set w [winfo width $c]
    set n $::tl(n)
    set i [expr {int(round(($x - 6) / double($w - 10) * ($n - 1)))}]
    set i [expr {max(0, min($n - 1, $i))}]
    set ::paused 1
    set ::back [expr {$n - 1 - $i}]
    show_pause
    render
}

# ---- pause and the clock ----

proc toggle_pause {} {
    if {$::mode eq "disconnected"} return
    set ::paused [expr {!$::paused}]
    if {!$::paused} { set ::back 0 }
    show_pause
    render
}
proc go_live {} {
    set ::paused 0
    set ::back 0
    show_pause
    render
}
proc step {d} {
    if {$::mode eq "disconnected"} return
    set ::paused 1
    set ::back [expr {max(0, min([model::count] - 1, $::back + $d))}]
    show_pause
    render
}
proc show_pause {} {
    if {$::paused} {
        .app.bar.pause configure -text "▶  Resume"
        ztk::class .app.bar.pause add paused
        .app.tl.h.p configure -text "▶"
        ztk::class .app.tl set timeline paused
        .app.bar.status configure -text "‖ Paused"
        ztk::class .app.bar.status set pill paused
    } else {
        .app.bar.pause configure -text "‖  Pause"
        ztk::class .app.bar.pause remove paused
        .app.tl.h.p configure -text "‖"
        ztk::class .app.tl set timeline
        .app.bar.status configure -text "● Live"
        ztk::class .app.bar.status set pill live
    }
    if {$::mode eq "disconnected"} {
        .app.bar.status configure -text "× Disconnected"
        ztk::class .app.bar.status set pill disconnected
    }
    .app.tl.h.live configure -state [expr {$::paused ? "normal" : "disabled"}]
    set st [expr {$::mode eq "disconnected" ? "disabled" : "normal"}]
    .app.bar.pause configure -state $st
    .app.tl.h.p configure -state $st
}

# Each sample adds a snapshot. While the view is paused, the cursor moves
# back by one, so the view stays on the same snapshot.
proc clock_tick {} {
    if {$::mode ne "disconnected"} {
        model::tick
        if {$::paused} { set ::back [expr {min([model::count] - 1, $::back + 1)}] }
        render
    }
    if {![info exists ::stopped]} { set ::clock_id [after $model::step clock_tick] }
}

# ---- the designed states ----

proc set_mode {m} {
    set ::mode $m
    if {$m eq "disconnected"} {
        set ::paused 0
        place .discon -in .app.body.pw.main.content -relx 0.5 -rely 0.38 -anchor center
        raise .discon
    } else {
        place forget .discon
    }
    show_pause
    rebuild_view
    render
}

# ---- navigation ----

proc go_route {r {record 1}} {
    if {$record && $r ne $::route} {
        lappend ::hback $::route
        set ::hfwd {}
    }
    set ::route $r
    set v [lindex $r 0 1]
    if {$v ne $::view} {
        set ::view $v
        show_view
    }
    open_pane
    render_crumbs
    render
    if {[pane_kind] in {thread proc} && [llength $::rows(side)]} {
        focus [expr {[pane_kind] eq "thread" ? ".app.body.pw.side.thread.hot" : ".app.body.pw.side.proc.conns"}]
    } elseif {[focus] eq "" || [string match .app.body.pw.side* [focus]] || [focus] eq "."} {
        focus_main_list
    }
}
proc focus_main_list {} {
    set M .app.body.pw.main.content
    focus [dict get [list overview $M.overview.list events $M.events.list network $M.network.list memory $M.memory.list frames $M.frames.cards] $::view]
}

proc go_view {v} { go_route [list [list view $v]] }
proc go_back {} {
    if {![llength $::hback]} {
        if {[llength $::route] > 1} { go_route [list [lindex $::route 0]] 1 }
        return
    }
    lappend ::hfwd $::route
    set r [lindex $::hback end]
    set ::hback [lrange $::hback 0 end-1]
    go_route $r 0
}
proc go_fwd {} {
    if {![llength $::hfwd]} return
    lappend ::hback $::route
    set r [lindex $::hfwd end]
    set ::hfwd [lrange $::hfwd 0 end-1]
    go_route $r 0
}

proc render_crumbs {} {
    set p .app.body.pw.main.crumbs.path
    foreach c [winfo children $p] { destroy $c }
    set items [list [list "app.tcl" [list [list view overview]]]]
    set i 0
    foreach c $::route {
        lassign $c kind id
        set text [switch $kind {
            view { set ::viewname($id) }
            thread { node_label $id }
            default { set id }
        }]
        lappend items [list $text [lrange $::route 0 $i]]
        incr i
    }
    set n 0
    foreach it $items {
        lassign $it text r
        if {$n} { L $p.s$n sep "›" }
        set l [L $p.c$n crumb $text]
        if {$n == [llength $items] - 1} { ztk::class $l add last }
        bind $l <Button-1> [list go_route $r]
        incr n
    }
    set M .app.body.pw.main.crumbs
    $M.back configure -state [expr {[llength $::hback] || [llength $::route] > 1 ? "normal" : "disabled"}]
    $M.fwd configure -state [expr {[llength $::hfwd] ? "normal" : "disabled"}]
}

proc pick {list id} {
    set ::sel($list) $id
    set ::focuslist [expr {$list eq "side" ? "side" : "main"}]
    if {$list eq "side"} {
        focus [expr {[pane_kind] eq "thread" ? ".app.body.pw.side.thread.hot" : ".app.body.pw.side.proc.conns"}]
    } else {
        focus_main_list
    }
    mark_selection $list
    if {$list eq "network"} { drill network $id }
}

# Enter: open the selected row one level down.
proc drill {list id} {
    set base [lindex $::route 0]
    switch $list {
        overview - memory { go_route [list $base [list thread $id]] }
        events { go_route [list $base [list proc [dict get $::timers $id proc]]] }
        network { go_route [list $base [list conn $id]] }
        side {
            switch [pane_kind] {
                thread { drill_proc $id }
                proc { drill_conn $id }
            }
        }
    }
}
proc drill_proc {p} {
    set r $::route
    if {[pane_kind] eq "proc"} { set r [lrange $r 0 end-1] }
    if {[pane_kind] eq "view"} { lappend r [list thread [pinfo $p node]] }
    go_route [concat $r [list [list proc $p]]]
}
proc drill_conn {c} {
    go_route [concat $::route [list [list conn $c]]]
}

proc current_list {} {
    set f [focus]
    if {[string match .app.body.pw.side* $f] && [pane_kind] in {thread proc}} { return side }
    return $::view
}

proc move {d} {
    set list [current_list]
    if {$list eq "frames"} {
        set ::sel(frames) [expr {max(0, min(59, $::sel(frames) + $d))}]
        render_frames [snap]
        return
    }
    set ids $::rows($list)
    if {![llength $ids]} return
    set i [lsearch -exact $ids $::sel($list)]
    set i [expr {max(0, min([llength $ids] - 1, $i + $d))}]
    set ::sel($list) [lindex $ids $i]
    mark_selection $list
}
proc enter {} {
    set list [current_list]
    if {$list eq "frames" || $::sel($list) eq ""} return
    drill $list $::sel($list)
}

# ---- the palette ----

w frame .scrim scrim
w frame .pal palette
w frame .pal.h palhead
L .pal.h.g {mono muted} "›"
w entry .pal.h.e palentry -width 40
.pal.h.e configure -placeholder "Jump to a thread, proc, socket, or command"
L .pal.h.k key "esc"
w frame .pal.items palitems
foreach i {0 1 2 3 4 5 6 7} {
    set r [w frame .pal.items.r$i pitem]
    L $r.k pkind "" -width 7
    L $r.n pname ""
    L $r.d muted ""
    w frame $r.g grow
    L $r.h muted ""
    clickable $r [list palette_run $i]
    bind $r <Motion> [list palette_hover $i]
}
w frame .pal.items.none empty
L .pal.items.none.t muted "No match. Try fewer letters."
w frame .pal.f palfoot
L .pal.f.a key "↑↓"
L .pal.f.at faint "move"
L .pal.f.b key "enter"
L .pal.f.bt faint "open"
L .pal.f.c key "esc"
L .pal.f.ct faint "close"
w frame .pal.f.g grow
L .pal.f.n faint ""
bind .scrim <Button-1> palette_close
bind .pal.h.e <KeyRelease> { if {"%K" ni {Up Down Return Escape}} palette_filter }
bind .pal.h.e <Down> { palette_move 1; break }
bind .pal.h.e <Up> { palette_move -1; break }
bind .pal.h.e <Return> { palette_run $::pal(sel); break }
bind .pal.h.e <Escape> { palette_close; break }

proc palette_items {} {
    set out {}
    foreach id $model::order {
        lappend out [list thread [node_label $id] "[ninfo $id kind]  ·  [ninfo $id caps]" [list go_route [list [list view overview] [list thread $id]]]]
    }
    foreach {p d} $model::procs {
        lappend out [list proc $p "[node_label [dict get $d node]]  line [dict get $d def]" [list go_route [list [list view overview] [list thread [dict get $d node]] [list proc $p]]]]
    }
    foreach c $model::connorder {
        lappend out [list socket "$c  [cinfo $c host]" "[cinfo $c peer]  ·  [cinfo $c rule]" [list go_route [list [list view network] [list conn $c]]]]
    }
    foreach v $::views {
        lappend out [list view $::viewname($v) "go to the view" [list go_view $v]]
    }
    lappend out [list command "Pause or resume the view" "P" toggle_pause]
    lappend out [list command "Go live" "back to now" go_live]
    lappend out [list command "Next theme" "Auto, Light, Dark  ·  T" cycle_theme]
    lappend out [list command "Copy the request as curl" "selected socket  ·  C" copy_curl]
    lappend out [list command "Show the empty state" "for review" {set_mode empty}]
    lappend out [list command "Show the disconnected state" "for review" {set_mode disconnected}]
    lappend out [list command "Show live data" "for review" {set_mode live}]
    return $out
}

# A fuzzy score: each letter of the query in order. A match at the start
# of a word and a run of letters score more. -1 is no match.
proc fuzzy {q text} {
    set q [string tolower [string map {" " ""} $q]]
    set t [string tolower $text]
    if {$q eq ""} { return 0 }
    set score 0
    set pos 0
    set prev -2
    foreach ch [split $q ""] {
        set i [string first $ch $t $pos]
        if {$i < 0} { return -1 }
        incr score 1
        if {$i == $prev + 1} { incr score 4 }
        if {$i == 0 || [string index $t $i-1] in {" " : _ . / -}} { incr score 3 }
        incr score [expr {-min(3, $i - $pos)}]
        set prev $i
        set pos [expr {$i + 1}]
    }
    return $score
}

proc palette_open {{text ""}} {
    place .scrim -in . -x 0 -y 0 -relwidth 1 -relheight 1
    place .pal -in . -relx 0.5 -y 56 -anchor n
    raise .scrim
    raise .pal
    .pal.h.e delete 0 end
    .pal.h.e insert 0 $text
    set ::pal(open) 1
    set ::pal(sel) 0
    palette_filter
    focus .pal.h.e
}
proc palette_close {} {
    place forget .pal
    place forget .scrim
    set ::pal(open) 0
    focus_main_list
}
proc palette_filter {} {
    set q [.pal.h.e get]
    set scored {}
    set i 0
    foreach it [palette_items] {
        set sc [fuzzy $q "[lindex $it 1] [lindex $it 0]"]
        if {$sc >= 0} { lappend scored [list [expr {$sc - [string length [lindex $it 1]] / 10.0}] $i $it] }
        incr i
    }
    if {$q ne ""} { set scored [lsort -real -decreasing -index 0 [lsort -integer -index 1 $scored]] }
    set ::pal(items) [lmap x [lrange $scored 0 7] { lindex $x 2 }]
    set ::pal(sel) 0
    .pal.f.n configure -text "[llength $scored] of [llength [palette_items]]"
    palette_show
}
proc palette_show {} {
    set n [llength $::pal(items)]
    foreach i {0 1 2 3 4 5 6 7} {
        set r .pal.items.r$i
        if {$i >= $n} { pack forget $r; continue }
        lassign [lindex $::pal(items) $i] kind name detail
        $r.k configure -text $kind
        $r.n configure -text $name
        $r.d configure -text $detail
        $r.h configure -text [expr {$i == $::pal(sel) ? "↵ open" : ""}]
        if {$i == $::pal(sel)} { ztk::class $r add selected } else { ztk::class $r remove selected }
        pack $r -fill x
    }
    if {$n == 0} { pack .pal.items.none -fill x } else { pack forget .pal.items.none }
}
proc palette_move {d} {
    set n [llength $::pal(items)]
    if {!$n} return
    set ::pal(sel) [expr {($::pal(sel) + $d + $n) % $n}]
    palette_show
}
proc palette_hover {i} {
    if {$i != $::pal(sel)} { set ::pal(sel) $i; palette_show }
}
proc palette_run {i} {
    set it [lindex $::pal(items) $i]
    if {$it eq ""} return
    palette_close
    uplevel #0 [lindex $it 3]
}
set ::pal(open) 0
set ::pal(items) {}

# ---- copy ----

proc conn_for_copy {} {
    if {[pane_kind] eq "conn"} { return [lindex $::route end 1] }
    return $::sel(network)
}
proc copy_curl {} {
    set c [conn_for_copy]
    set tr [dict get $model::traffic $c]
    set cmd "curl -X [dict get $tr method] '[dict get $tr url]'"
    foreach h [dict get $tr req] {
        lassign $h k v
        if {[string index $k 0] eq ":"} continue
        if {[secret $k]} { set v "<masked>" }
        append cmd " \\\n  -H '$k: $v'"
    }
    clipboard clear
    clipboard append $cmd
    set ::copied $cmd
    copied_msg "✓ Copied curl for $c (secrets masked)"
}
proc copy_json {} {
    set c [conn_for_copy]
    set s [snap]
    lassign [conn_of $s $c] isopen in out
    set j "\{\"chan\": \"$c\", \"peer\": \"[cinfo $c peer]\", \"rule\": \"[cinfo $c rule]\", \"tls\": \"[cinfo $c tls]\", \"in\": $in, \"out\": $out\}"
    clipboard clear
    clipboard append $j
    set ::copied $j
    copied_msg "✓ Copied JSON for $c"
}
proc copied_msg {text} {
    if {[winfo exists .app.body.pw.side.conn.act.msg]} { .app.body.pw.side.conn.act.msg configure -text $text }
    catch {ztk::toast $text}
}

# ---- keys ----

proc in_entry {} {
    set f [focus]
    expr {$f ne "" && [winfo exists $f] && [winfo class $f] in {Entry TEntry}}
}
proc key {k} {
    if {$::pal(open)} return
    set entry [in_entry]
    switch -- $k {
        palette { palette_open; return }
        down { move 1 }
        up { move -1 }
        enter { enter }
        esc {
            if {$entry} {
                set ::filter($::view) ""
                .app.body.pw.main.crumbs.filter delete 0 end
                rebuild_view
                render
                focus_main_list
            } elseif {[llength $::route] > 1} {
                go_route [lrange $::route 0 end-1]
            }
        }
        back { if {!$entry} go_back }
        fwd { go_fwd }
        default {
            if {$entry} return
            switch -- $k {
                pause { toggle_pause }
                older { step 1 }
                newer { step -1 }
                older10 { step 10 }
                newer10 { step -10 }
                filter { focus .app.body.pw.main.crumbs.filter }
                theme { cycle_theme }
                copy { if {[pane_kind] eq "conn"} copy_curl }
                1 - 2 - 3 - 4 - 5 { go_view [lindex $::views $k-1] }
            }
        }
    }
}
bind . <Control-k> { key palette; break }
catch { bind . <Command-k> { key palette; break } }
bind . <Down> { key down }
bind . <Up> { key up }
bind . <Return> { key enter }
bind . <Escape> { key esc }
bind . <BackSpace> { key back }
bind . <Alt-Left> { key back }
bind . <Alt-Right> { key fwd }
foreach {seq k} {<Key-j> down <Key-k> up <Key-p> pause <space> pause <bracketleft> older <bracketright> newer
    <braceleft> older10 <braceright> newer10 <slash> filter <Key-t> theme <Key-c> copy
    <Key-1> 1 <Key-2> 2 <Key-3> 3 <Key-4> 4 <Key-5> 5} {
    bind . $seq [list key $k]
}

# ---- the sizes ----
# A narrow window shows only the glyphs of the views and four tiles. A
# narrow main pane hides the columns of the overview from the right: the
# capabilities, then the kind and the CPU, then the state word.
proc fit {} {
    set narrow [expr {[winfo width .] < 980}]
    if {![info exists ::narrow] || $::narrow != $narrow} {
        set ::narrow $narrow
        foreach v $::views {
            foreach c {n c} { if {$narrow} { flex forget .app.body.nav.$v.$c } }
            set k 0
            foreach c {g n grow c k} {
                if {!$narrow || $c ni {n c}} { flex .app.body.nav.$v.$c -order $k }
                incr k
            }
        }
        if {$narrow} { ztk::class .app.body.nav add compact } else { ztk::class .app.body.nav remove compact }
        if {$narrow} {
            flex forget .app.body.nav.h .app.body.nav.foot .app.sum.ev .app.sum.nodes
        } else {
            flex .app.body.nav.h -order -1
            flex .app.body.nav.foot -order 99
        }
        set k 0
        foreach id {nodes cu mem net ev fr} {
            if {!$narrow || $id ni {nodes ev}} { flex .app.sum.$id -order $k }
            incr k
        }
        .app.bar.search configure -text [expr {$narrow ? "Jump to…   Ctrl K" : "Jump to a thread, proc, socket, or command…        Ctrl K"}]
        .app.bar.t.sub configure -text [expr {$narrow ? "pid 48211  ·  read" : "pid 48211  ·  up 00:12:40  ·  level read"}]
    }
    fit_columns
}
proc fit_columns {} {
    set mw [winfo width .app.body.pw.main]
    set level [expr {$mw >= 860 ? 0 : $mw >= 700 ? 1 : $mw >= 560 ? 2 : $mw >= 440 ? 3 : 4}]
    if {[info exists ::level] && $::level == $level} return
    set ::level $level
    set hide [lindex {{} {caps} {caps kind cpu} {caps kind cpu st} {caps kind cpu st sp mem}} $level]
    set cols {g name kind st cu sp cpu mb mem caps}
    set heads {g c0 name c1 kind c2 st c3 cu c4 sp c5 cpu c6 mb c7 caps c8}
    set O .app.body.pw.main.content.overview.list
    foreach id $model::order {
        set k 0
        foreach c $cols {
            if {$c in $hide} { flex forget $O.r$id.$c } else { flex $O.r$id.$c -order $k }
            incr k
        }
    }
    set k 0
    foreach {c h} $heads {
        if {$c eq "mem"} continue
        if {$c in $hide} { flex forget $O.h.$h } else { flex $O.h.$h -order $k }
        incr k
    }
    # The network list: the rule and the rate go first.
    set N .app.body.pw.main.content.network.list
    set nh [lindex {{} {} {sp} {sp rule} {sp rule tls out}} $level]
    foreach c $model::connorder {
        set k 0
        foreach x {g id peer rule g2 tls in out sp} {
            if {$x in $nh} { flex forget $N.r$c.$x } else { flex $N.r$c.$x -order $k }
            incr k
        }
    }
    set k 0
    foreach {x h} {g c0 id c1 peer c2 rule c3 tls c4 in c5 out c6 sp c7} {
        if {$x in $nh} { flex forget $N.h.$h } else { flex $N.h.$h -order $k }
        incr k
    }
}
bind . <Configure> { if {"%W" eq "."} fit }
bind .app.body.pw.main <Configure> { fit_columns }

# ---- start ----

model::init
if {$freeze ne ""} {
    for {set i 0} {$i < $freeze} {incr i} { model::tick }
}
chart::palette $::tokens([scheme])
apply_theme
update
fit
set v [opt -view overview]
set r [list [list view $v]]
foreach c [split [opt -route ""] ,] { if {$c ne ""} { lappend r [split $c =] } }
show_view
go_route $r 0
set ::hback {}
render_crumbs
if {[set b [opt -back 0]] > 0} {
    set ::paused 1
    set ::back $b
    show_pause
}
set st [opt -state live]
if {$st ne "live"} { set ::mode $st; set_mode $st }
show_pause
update idletasks
render
if {"-palette" in $argv} { palette_open [string map {_ " "} [opt -palette ""]] }
if {$freeze eq ""} { set ::clock_id [after $model::step clock_tick] }
if {[set ms [opt -exit-after ""]] ne ""} { after $ms {after cancel $::clock_id; set ::stopped 1} }
if {[set tf [opt -test ""]] ne ""} { source $tf }
