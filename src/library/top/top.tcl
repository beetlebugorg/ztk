# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The observe panel of ztk: `ztk top PID|ADDRESS`, or
#! `ztk top -fixture FILE` for the tests and the pictures of the docs.
#!
#! The panel reads one snapshot of the service at each tick (5 a second)
#! with `::ztk::priv::observe::snapshot` (src/topclient.zig)
#! and keeps the last 60 in a ring. `::ztk::priv::observe::parse` turns
#! the line of the service into a dict of fixed fields, with each number
#! checked and each text cleaned (src/observedata.zig). The panel shows
#! each value only as the -text of a label or as a point of a chart: no
#! value of the service goes to subst, eval, a variable name, a widget
#! path, a tag, or an option. A widget of a node has the index of its row
#! in its path.
#!
#! With -fixture, each tick reads the next line of FILE, and the panel
#! stays on the last one. -freeze N reads N lines at once and stops, for
#! a picture. -view frames opens the view of the frames. -check prints
#! the count of labels and of labels with a control character, and ends
#! the program (tests/top.sh).
#!
#! The look and the charts come from the mock-up of the design
#! (examples/observe-mock): the stylesheet is top.css and the charts are
#! charts.tcl, which main.zig puts before this script.

namespace eval top {
    variable ring {}
    variable cap 60
    variable lines {}
    variable pos 0
    variable target ""
    variable view overview
    variable sel 0
    variable paused 0
    variable state live
    variable rows 0
    # The text of the last error of the connection: a text of ztk.
    variable reason ""
}

proc top::opt {name default} {
    set i [lsearch -exact $::argv $name]
    if {$i < 0} { return $default }
    lindex $::argv $i+1
}

# ---- the tokens of the stylesheet ----

proc top::read_tokens {} {
    set css $::ztk::priv::top_css
    set i [string first ":root \{" $css]
    set light [string range $css [string first "\{" $css $i]+1 [string first "\}" $css $i]-1]
    set m [string first "prefers-color-scheme: dark" $css]
    set j [string first ":root \{" $css $m]
    set dark [string range $css [string first "\{" $css $j]+1 [string first "\}" $css $j]-1]
    foreach scheme {light dark} {
        set d {}
        foreach {- k v} [regexp -all -inline -- {--([a-z0-9-]+):\s*([^;]+);} [set $scheme]] { dict set d $k [string trim $v] }
        set ::top::tokens($scheme) $d
    }
}

proc top::apply_theme {} {
    chart::palette $::top::tokens([ztk::style scheme])
    render
}

# ---- format ----

namespace eval fmt {}
proc fmt::si {n} {
    if {$n eq ""} { return "?" }
    set n [expr {double($n)}]
    if {$n >= 1e9} { return [format %.1fG [expr {$n / 1e9}]] }
    if {$n >= 1e6} { return [format %.1fM [expr {$n / 1e6}]] }
    if {$n >= 1e4} { return [format %.0fK [expr {$n / 1e3}]] }
    return [format %.0f $n]
}
proc fmt::mib {n} {
    if {$n eq ""} { return "?" }
    format %.1f [expr {$n / 1048576.0}]
}
proc fmt::ms {us} {
    if {$us eq ""} { return "?" }
    if {$us < 1000} { return "$us µs" }
    format "%.1f ms" [expr {$us / 1000.0}]
}
proc fmt::uptime {ms} {
    if {$ms eq ""} { return "?" }
    set s [expr {$ms / 1000}]
    format %02d:%02d:%02d [expr {$s / 3600}] [expr {$s / 60 % 60}] [expr {$s % 60}]
}
proc fmt::num {n} { expr {$n eq "" ? "?" : $n} }

# ---- helpers ----

proc top::w {cmd path classes args} {
    $cmd $path {*}$args
    if {$classes ne ""} { ztk::class $path add {*}$classes }
    return $path
}
proc top::L {path classes text args} { w label $path $classes -text $text -anchor w {*}$args }

proc top::clickable {path script} {
    foreach c [concat $path [descendants $path]] {
        if {[winfo class $c] eq "Button"} continue
        bind $c <Button-1> $script
    }
}
proc top::descendants {path} {
    set out {}
    foreach c [winfo children $path] { lappend out $c {*}[descendants $c] }
    return $out
}

# The snapshot at the end of the ring, or an empty dict.
proc top::snap {} {
    variable ring
    if {[llength $ring] == 0} { return {} }
    lindex $ring end
}

# A value of each snapshot of the ring: LAMBDA gets the snapshot and
# ARGS. An empty value counts as 0.
proc top::series {lambda args} {
    variable ring
    set out {}
    foreach s $ring {
        set v [apply $lambda $s {*}$args]
        lappend out [expr {$v eq "" ? 0 : $v}]
    }
    return $out
}

# ---- the window ----

proc top::build {} {
    wm title . "ztk top"
    wm geometry . [opt -size 1100x700]
    wm minsize . 760 520
    ztk::style add $::ztk::priv::top_css
    font create ChartFont -family Inter -size -10

    w frame .app app
    pack .app -fill both -expand 1

    w frame .app.bar toolbar
    L .app.bar.logo logo "ob"
    w frame .app.bar.t col
    L .app.bar.t.title app-title "-"
    L .app.bar.t.sub {mono muted} "-"
    L .app.bar.status {pill live} "● Live"
    w frame .app.bar.g grow
    w button .app.bar.pause icon -text "‖  Pause" -command top::toggle_pause
    ztk::tooltip .app.bar.status "The state of the connection to the program."
    ztk::tooltip .app.bar.pause "Pause the view. The program runs on (P)."

    w frame .app.sum summary
    foreach {id cap} {nodes Interpreters cu Compute mem Memory fr Frames wd Widgets} {
        set t [w frame .app.sum.$id tile]
        L $t.cap section [string toupper $cap]
        w frame $t.r row
        L $t.r.v big "-"
        if {$id in {cu fr}} {
            w canvas $t.r.c spark -width 56 -height 22 -highlightthickness 0 -borderwidth 0
        }
        L $t.sub muted "-"
    }
    clickable .app.sum.nodes {top::go_view overview}
    clickable .app.sum.cu {top::go_view overview}
    clickable .app.sum.fr {top::go_view frames}
    clickable .app.sum.wd {top::go_view frames}
    ztk::tooltip .app.sum.cu "Compute units each second of the whole program. The line is the last 60 samples."
    ztk::tooltip .app.sum.fr "The 99th percentile of the frame time of the ztk window, last 256 frames. A late frame needed more than 16.7 ms of work (one refresh at 60 Hz), and a slow frame more than 100 ms. A Debug build of ztk has many late frames."

    w frame .app.body body
    w frame .app.body.nav nav
    L .app.body.nav.h section "VIEWS"
    set k 1
    foreach {v glyph name} {overview ◆ Overview frames □ Frames} {
        set n [w frame .app.body.nav.$v navitem]
        L $n.g navglyph $glyph
        L $n.n navname $name
        w frame $n.grow grow
        L $n.c count ""
        L $n.k key $k
        clickable $n [list top::go_view $v]
        incr k
    }
    w frame .app.body.nav.grow grow
    w frame .app.body.nav.foot navfoot
    L .app.body.nav.foot.a faint "protocol 1  ·  level read"
    L .app.body.nav.foot.b faint "-"

    ttk::panedwindow .app.body.pw -orient horizontal
    ztk::class .app.body.pw add grow
    set M [w frame .app.body.pw.main main]
    set S [w frame .app.body.pw.side side]
    .app.body.pw add $M -weight 3
    .app.body.pw add $S -weight 2

    w frame $M.content content
    # Overview: the tree of the program.
    set O [w frame $M.content.overview screen]
    w frame $O.list list
    ztk::class $O.list add grow
    thead $O.list.h {{"" 2} {NAME 18} {KIND 7} {STATE 6} {CU/S 7 e} {"TREND, 12 S" 15} {"MEMORY / LIMIT" 25} {PROC 0}}
    L $O.list.prog {mono muted} "-"
    $O.list.prog configure -padx 8 -pady 4
    w frame $O.list.rows col

    # Frames.
    set F [w frame $M.content.frames screen]
    w frame $F.chart card
    w frame $F.chart.h row
    L $F.chart.h.t section "STAGES, P50 OF EACH SAMPLE"
    w frame $F.chart.h.g grow
    w frame $F.chart.h.lg legend
    set i 1
    foreach st {events style layout paint render} {
        w frame $F.chart.h.lg.$st lg
        w frame $F.chart.h.lg.$st.s [list swatch s$i] -width 10 -height 10
        L $F.chart.h.lg.$st.n muted $st
        incr i
    }
    w canvas $F.chart.c spark -height 140 -width 400 -highlightthickness 0 -borderwidth 0 -takefocus 0
    w frame $F.cards cards
    w frame $F.cards.t card
    L $F.cards.t.t section "STAGES, LAST 256 FRAMES"
    w frame $F.cards.t.h row
    L $F.cards.t.h.n faint "" -width 8
    w frame $F.cards.t.h.g grow
    L $F.cards.t.h.a faint "p50" -width 9 -anchor e
    L $F.cards.t.h.b faint "p99" -width 9 -anchor e
    foreach st {events style layout paint render frame} {
        w frame $F.cards.t.$st row
        L $F.cards.t.$st.n muted $st -width 8
        w frame $F.cards.t.$st.g grow
        L $F.cards.t.$st.a num "" -width 9 -anchor e
        L $F.cards.t.$st.b num "" -width 9 -anchor e
    }
    w frame $F.cards.c card
    L $F.cards.c.t section "COUNTS"
    foreach {k label} {frames "frames drawn" late "late, over 16.7 ms" slow "slow, over 100 ms" widgets widgets first "first frame"} {
        w frame $F.cards.c.$k row
        L $F.cards.c.$k.n muted $label
        w frame $F.cards.c.$k.g grow
        L $F.cards.c.$k.v num "" -anchor e
    }
    L $F.cards.c.none {muted} "" -wraplength 260

    # The detail pane of the selected node.
    w frame $S.head panehead
    L $S.head.t h2 "-"
    L $S.head.k {pill info} "-"
    L $S.sub {mono muted} "-"
    w frame $S.caps chips
    L $S.st section "STACK, INNERMOST FIRST"
    w frame $S.stack col
    L $S.wt section "WEBASSEMBLY"
    w frame $S.wasm col
    foreach c {head sub caps st stack wt wasm} { pack $S.$c -fill x -anchor w -pady 2 }

    w frame .app.status row
    L .app.status.t {faint mono} ""

    bind . <Key-1> {top::go_view overview}
    bind . <Key-2> {top::go_view frames}
    bind . <Key-p> top::toggle_pause
    bind . <<SchemeChanged>> top::apply_theme
}

proc top::thead {path cols} {
    w frame $path thead
    set i 0
    foreach c $cols {
        lassign $c text width anchor
        set l [L $path.c$i "" $text -width $width -anchor [expr {$anchor eq "" ? "w" : $anchor}]]
        if {$width eq 0} { $l configure -width 0; ztk::class $l add grow }
        incr i
    }
}

proc top::go_view {v} {
    variable view
    set view $v
    foreach x {overview frames} {
        ztk::class .app.body.nav.$x [expr {$x eq $v ? "add" : "remove"}] selected
        if {$x eq $v} {
            pack .app.body.pw.main.content.$x -fill both -expand 1
        } else {
            pack forget .app.body.pw.main.content.$x
        }
    }
    render
}

proc top::toggle_pause {} {
    variable paused
    set paused [expr {!$paused}]
    .app.bar.pause configure -text [expr {$paused ? "▶  Resume" : "‖  Pause"}]
    render
}

proc top::pick {i} {
    variable sel
    set sel $i
    render
}

# ---- the data ----

# The next line: from the fixture, or from the service.
proc top::fetch {} {
    variable lines
    variable pos
    variable target
    if {$target eq ""} {
        if {$pos >= [llength $lines]} { return "" }
        set l [lindex $lines $pos]
        incr pos
        return $l
    }
    ::ztk::priv::observe::snapshot $target
}

proc top::tick {} {
    variable ring
    variable cap
    variable state
    variable paused
    if {!$paused} {
        if {[catch {fetch} line]} {
            set state disconnected
            set ::top::reason $line
        } elseif {$line ne ""} {
            if {[catch {::ztk::priv::observe::parse $line} s]} {
                set state disconnected
            } else {
                set state live
                lappend ring $s
                if {[llength $ring] > $cap} { set ring [lrange $ring end-[expr {$cap - 1}] end] }
            }
        }
        render
    }
    after 200 top::tick
}

# ---- rendering ----

proc top::render {} {
    variable view
    set s [snap]
    if {$s eq ""} {
        .app.bar.t.title configure -text "ztk top"
        if {$::top::state eq "disconnected"} {
            .app.bar.t.sub configure -text $::top::reason
            .app.bar.status configure -text "○ Disconnected"
            ztk::class .app.bar.status set pill disconnected
        } else {
            .app.bar.t.sub configure -text "waiting for the first snapshot"
        }
        return
    }
    render_bar $s
    render_summary $s
    render_overview $s
    render_side $s
    if {$view eq "frames"} { render_frames $s }
}

proc top::render_bar {s} {
    variable state
    variable paused
    .app.bar.t.title configure -text [dict get $s program]
    .app.bar.t.sub configure -text "pid [fmt::num [dict get $s pid]]  ·  up [fmt::uptime [dict get $s t]]  ·  level read"
    if {$paused} {
        .app.bar.status configure -text "‖ Paused"
        ztk::class .app.bar.status set pill paused
    } elseif {$::top::target eq ""} {
        # Snapshots from a file, with -fixture.
        .app.bar.status configure -text "● Recorded"
        ztk::class .app.bar.status set pill info
    } elseif {$state eq "live"} {
        .app.bar.status configure -text "● Live"
        ztk::class .app.bar.status set pill live
    } else {
        .app.bar.status configure -text "○ Disconnected"
        ztk::class .app.bar.status set pill disconnected
    }
    .app.body.nav.foot.b configure -text "[fmt::num [dict get $s hz]] Hz  ·  [llength $::top::ring] samples"
}

proc top::sum {s key} {
    set t 0
    foreach n [dict get $s nodes] {
        set v [dict get $n $key]
        if {$v ne ""} { incr t $v }
    }
    return $t
}

proc top::render_summary {s} {
    set S .app.sum
    set nodes [dict get $s nodes]
    set busy 0
    foreach n $nodes { if {[dict get $n state] eq "busy"} { incr busy } }
    $S.nodes.r.v configure -text [llength $nodes]
    $S.nodes.sub configure -text "$busy busy"
    $S.cu.r.v configure -text [fmt::si [sum $s units_s]]
    $S.cu.sub configure -text "cu/s  ·  [fmt::si [sum $s units]] in all"
    chart::spark $S.cu.r.c [series {s { top::sum $s units_s }}] -area 1
    set lim 0
    set unlimited 0
    foreach n $nodes {
        set l [dict get $n mem_limit]
        if {$l eq ""} { incr unlimited } else { incr lim $l }
    }
    $S.mem.r.v configure -text "[fmt::mib [sum $s mem]] MiB"
    $S.mem.sub configure -text [expr {$unlimited ? "peak [fmt::mib [sum $s mem_peak]] MiB" : "of [fmt::mib $lim] MiB in limits"}]
    set z [dict get $s ztk]
    .app.body.nav.overview.c configure -text [llength $nodes]
    if {$z eq ""} {
        $S.fr.r.v configure -text "-"
        $S.fr.sub configure -text "no ztk window"
        $S.wd.r.v configure -text "-"
        $S.wd.sub configure -text "no ztk window"
        $S.fr.r.c delete chart
        .app.body.nav.frames.c configure -text "-"
        return
    }
    $S.fr.r.v configure -text [fmt::ms [dict get $z frame p99]]
    $S.fr.sub configure -text "p99  ·  [fmt::num [dict get $z slow]] slow  ·  [fmt::num [dict get $z late]] late"
    chart::spark $S.fr.r.c [series {s {
        set z [dict get $s ztk]
        expr {$z eq "" ? 0 : [dict get $z frame p99]}
    }}] -color s4 -area 1
    $S.wd.r.v configure -text [fmt::num [dict get $z widgets]]
    $S.wd.sub configure -text "first frame [fmt::ms [dict get $z first_frame_us]]"
    .app.body.nav.frames.c configure -text [fmt::num [dict get $z slow]]
}

# Makes or removes rows so the list has N rows.
proc top::ensure_rows {n} {
    variable rows
    set R .app.body.pw.main.content.overview.list.rows
    while {$rows < $n} {
        set r [w frame $R.r$rows tr]
        L $r.g {state idle} "○" -width 2
        L $r.name mono "" -width 18
        L $r.kind kind "" -width 7
        L $r.st {mono muted} "" -width 6
        L $r.cu num "" -width 7 -anchor e
        w canvas $r.sp spark -width 110 -height 20 -highlightthickness 0 -borderwidth 0
        w canvas $r.mb spark -width 70 -height 10 -highlightthickness 0 -borderwidth 0
        L $r.mem {num muted} "" -width 16
        L $r.proc {mono muted} ""
        ztk::class $r.proc add grow
        clickable $r [list top::pick $rows]
        incr rows
    }
    while {$rows > $n} {
        incr rows -1
        destroy $R.r$rows
    }
}

# The depth of each node in the tree, from its parent ids.
proc top::depths {nodes} {
    set parent {}
    foreach n $nodes { dict set parent [dict get $n id] [dict get $n parent] }
    set out {}
    foreach n $nodes {
        set d 0
        set p [dict get $n parent]
        while {$p ne "" && $p != 0 && [dict exists $parent $p] && $d < 8} {
            incr d
            set p [dict get $parent $p]
        }
        lappend out $d
    }
    return $out
}

proc top::render_overview {s} {
    variable sel
    set nodes [dict get $s nodes]
    set O .app.body.pw.main.content.overview
    $O.list.prog configure -text "▾ [dict get $s program]  pid [fmt::num [dict get $s pid]]  ·  [llength $nodes] interpreters and threads"
    ensure_rows [llength $nodes]
    if {$sel >= [llength $nodes]} { set sel 0 }
    set i 0
    foreach n $nodes d [depths $nodes] {
        set r $O.list.rows.r$i
        set st [dict get $n state]
        set glyph [dict get {busy ● idle ○ wait ◌ blocked ◌ ended ✕ ? ?} $st]
        $r.g configure -text $glyph
        ztk::class $r.g set state [expr {$st eq "?" ? "idle" : $st}]
        $r.name configure -text "[string repeat "  " $d][expr {$d ? "└ " : ""}][dict get $n name]"
        $r.kind configure -text [dict get $n kind]
        $r.st configure -text $st
        $r.cu configure -text [fmt::si [dict get $n units_s]]
        chart::spark $r.sp [series {{s id} {
            foreach n [dict get $s nodes] { if {[dict get $n id] eq $id} { return [dict get $n units_s] } }
            return 0
        }} [dict get $n id]] -color [expr {$st eq "idle" ? "faint" : "accent"}]
        set mem [dict get $n mem]
        set lim [dict get $n mem_limit]
        if {$lim eq "" || $lim == 0 || $mem eq ""} {
            $r.mb delete all
            $r.mem configure -text "[fmt::mib $mem] MiB"
        } else {
            set frac [expr {min(1.0, double($mem) / $lim)}]
            chart::meter $r.mb $frac [expr {$frac > 0.8 ? "bad" : $frac > 0.6 ? "warn" : ""}]
            $r.mem configure -text "[fmt::mib $mem]/[fmt::mib $lim] MiB"
        }
        set p [dict get $n proc]
        set line [dict get $n line]
        $r.proc configure -text [expr {$p eq "" ? "-" : $line eq "" || $line == 0 ? $p : "$p:$line"}]
        ztk::class $r [expr {$i == $sel ? "add" : "remove"}] selected
        incr i
    }
}

proc top::render_side {s} {
    variable sel
    set S .app.body.pw.side
    set nodes [dict get $s nodes]
    foreach c [winfo children $S.caps] { destroy $c }
    foreach c [winfo children $S.stack] { destroy $c }
    foreach c [winfo children $S.wasm] { destroy $c }
    if {[llength $nodes] == 0} {
        $S.head.t configure -text "-"
        return
    }
    set n [lindex $nodes $sel]
    $S.head.t configure -text [dict get $n name]
    $S.head.k configure -text [dict get $n kind]
    $S.sub configure -text "[dict get $n state]  ·  [fmt::si [dict get $n units]] cu in all  ·  [fmt::num [dict get $n gcs]] collections"
    set i 0
    foreach c [dict get $n caps] { L $S.caps.c$i chip $c; incr i }
    if {$i == 0} { L $S.caps.none {chip none} "no capability" }
    set i 0
    foreach f [dict get $n stack] { L $S.stack.f$i mono $f; incr i }
    if {$i == 0} { L $S.stack.none muted "idle: no proc runs" }
    set i 0
    foreach x [dict get $n wasm] {
        L $S.wasm.w$i mono "[dict get $x name]  [dict get $x module]  [fmt::num [dict get $x pages]] pages  [fmt::num [dict get $x calls]] calls  [dict get $x engine]"
        incr i
    }
    if {$i == 0} { L $S.wasm.none muted "no instance" }
}

proc top::render_frames {s} {
    set F .app.body.pw.main.content.frames
    set z [dict get $s ztk]
    if {$z eq ""} {
        $F.cards.c.none configure -text "This program has no ztk window: start a ztk app with ztk --observe."
        $F.chart.c delete all
        return
    }
    $F.cards.c.none configure -text ""
    set rows {}
    foreach x $::top::ring {
        set zz [dict get $x ztk]
        if {$zz eq ""} continue
        set row {}
        foreach st {events style layout paint render} {
            set v [dict get $zz stages $st p50]
            lappend row [expr {$v eq "" ? 0 : $v / 1000.0}]
        }
        lappend rows $row
    }
    chart::columns $F.chart.c $rows {s1 s2 s3 s4 s5} 16.6 -1
    foreach st {events style layout paint render} {
        $F.cards.t.$st.a configure -text [fmt::ms [dict get $z stages $st p50]]
        $F.cards.t.$st.b configure -text [fmt::ms [dict get $z stages $st p99]]
    }
    $F.cards.t.frame.a configure -text [fmt::ms [dict get $z frame p50]]
    $F.cards.t.frame.b configure -text [fmt::ms [dict get $z frame p99]]
    foreach k {frames late slow widgets} { $F.cards.c.$k.v configure -text [fmt::num [dict get $z $k]] }
    $F.cards.c.first.v configure -text [fmt::ms [dict get $z first_frame_us]]
}

# ---- start ----

proc top::main {} {
    variable lines
    variable target
    variable pos
    read_tokens
    build
    set fixture [opt -fixture ""]
    if {$fixture ne ""} {
        set f [open $fixture]
        set lines [split [string trim [read $f]] \n]
        close $f
    } else {
        set target [lindex $::argv 0]
        if {$target eq "" || [string match -* $target]} {
            puts stderr "usage: ztk top PID|ADDRESS"
            exit 2
        }
    }
    apply_theme
    go_view [opt -view overview]
    update idletasks
    set w [winfo width .app.body.pw]
    if {$w > 100} { .app.body.pw sashpos 0 [expr {int($w * 0.64)}] }
    set freeze [opt -freeze ""]
    if {$freeze ne ""} {
        for {set i 0} {$i < $freeze} {incr i} {
            # A failed fetch counts as a sample with no snapshot.
            if {[catch {fetch} line]} { set ::top::state disconnected; set ::top::reason $line; continue }
            if {$line eq ""} break
            # A line that is no snapshot is skipped, as in tick.
            if {![catch {::ztk::priv::observe::parse $line} snap]} { lappend ::top::ring $snap }
        }
        set ::top::ring [lrange $::top::ring end-59 end]
        render
        if {[opt -check ""] ne ""} { check }
        return
    }
    tick
}

# Prints "labels N control K samples S": K counts the labels whose text
# has a control character (C0, DEL, C1), and S the snapshots in the ring.
# Then the program ends.
proc top::check {} {
    set n 0
    set bad 0
    foreach c [descendants .] {
        if {[winfo class $c] ne "Label"} continue
        incr n
        if {[regexp {[\x00-\x1f\x7f-\x9f]} [$c cget -text]]} { incr bad }
    }
    puts "labels $n control $bad samples [llength $::top::ring]"
    exit 0
}

top::main
