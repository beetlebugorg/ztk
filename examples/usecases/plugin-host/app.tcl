# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! Plugin Host: a ztk text tool that runs plugins that it does not trust.
#!
#! Each run of a plugin is a new thread at the isolation level `process`:
#! a child process in the sandbox of the system. The table `plugins` below
#! gives the capabilities and the compute limit of each plugin. A thread
#! gets only these capabilities, and never `thread`, so it cannot send a
#! script back to the window. The memory limit of each thread is the
#! default of the thread group, 256 MiB.
#!
#! The first `thread::send` loads the plugin. The second one calls
#! `run TEXT` with -async, so the event loop of the window runs while the
#! plugin works. The result goes into a variable. A compute limit or a
#! memory limit ends the script of the thread with an error, which goes to
#! the proc of `thread::errorproc`. The window runs one plugin at a time
#! from a queue, so the list of runs has the order of the clicks.
#!
#!   ztk --allow thread,meter,event --root DIR app.tcl ?-demo? ?-size WxH?
#!
#! DIR is the folder of this file. A plugin with `file` reads the files of
#! DIR only. -demo runs each plugin one time and then ends the script, so
#! `ztk --headless --screenshot` writes the picture. -size gives the size of
#! the window, 1100x700 by default. app.css has the layout and the colors.

set here [file dirname [file normalize [info script]]]
set demo [expr {"-demo" in $argv}]

# The plugins and the capabilities that the host gives each one. A plugin
# gets no capability unless this table lists it.
set plugins {
    title-case  {caps {}               compute 2000000}
    word-stats  {caps {}               compute 2000000}
    spin        {caps {}               compute 20000000}
    hog         {caps {}               compute 50000000}
    snoop       {caps {file channels}  compute 2000000}
    phone-home  {caps {}               compute 2000000}
}

# What the sidebar shows for each plugin: the name, the publisher, the
# version, a short text, and the letters and the color of its icon.
set about {
    title-case  {name "Title Case"     by "Inkwell Labs"    version 1.4.2 icon Tc color 1 text "Capitalizes the first letter of each word."}
    word-stats  {name "Word Stats"     by "Northwind Tools" version 2.0.1 icon Ws color 2 text "Counts the words and lists the most frequent ones."}
    spin        {name "Smart Reflow"   by "Quickdraft"      version 0.9.0 icon Sr color 3 text "Reflows paragraphs. This build loops with no end."}
    hog         {name "Cache Warmer"   by "Fastpath"        version 3.1.0 icon Cw color 4 text "Preloads text into memory. It never stops."}
    snoop       {name "Note Sync"      by "Harbor Notes"    version 1.0.3 icon Ns color 5 text "Syncs notes. It also tries to read other files."}
    phone-home  {name "Usage Insights" by "Metricly"        version 2.2.0 icon Ui color 6 text "Sends usage data to a server."}
}

proc readfile {path} {
    set f [open $path]
    set s [read $f]
    close $f
    return $s
}

proc about {name key} { dict get $::about $name $key }

# ---- the window ----
# The stylesheet app.css lays out each frame with a class (display: flex)
# and gives the colors, so this part makes the widgets and their classes.

proc classed {cmd path classes args} {
    $cmd $path {*}$args
    ztk::class $path add {*}$classes
    return $path
}

ztk::style load app.css
wm title . "Plugin Host"
set size 1100x700
if {[set i [lsearch $argv -size]] >= 0} { set size [lindex $argv $i+1] }
wm geometry . $size

classed frame .app app
pack .app -fill both -expand 1

# The toolbar: the name of the app, the ticks of the event loop, and the
# buttons.
classed frame .app.bar toolbar
classed label .app.bar.logo logo -text PH
classed label .app.bar.title app-title -text "Plugin Host"
classed label .app.bar.sub muted -text "Sandboxed text tools"
classed frame .app.bar.space grow -height 1
classed label .app.bar.ticks pill -textvariable ::ticks_text
button .app.bar.clear -text "Clear runs" -command clear_runs
classed button .app.bar.all primary -text "Run all" -command {foreach {name spec} $::plugins { queue $name }}

classed frame .app.body body

# The sidebar: one row for each plugin, with a dot for its state.
classed frame .app.body.side sidebar
classed label .app.body.side.head section -text "INSTALLED PLUGINS" -anchor w
set row 0
foreach {name spec} $plugins {
    set r [classed frame .app.body.side.p$row plugin]
    classed label $r.icon [list icon icon-[about $name color]] -text [about $name icon] -width 3
    classed frame $r.text column
    classed label $r.text.name strong -text [about $name name] -anchor w
    classed label $r.text.id mono -text "$name  v[about $name version]" -anchor w
    classed frame $r.grow grow -height 1
    classed frame $r.dot [list dot idle] -width 8 -height 8
    foreach w [list $r $r.icon $r.text $r.text.name $r.text.id $r.grow] { bind $w <Button-1> [list select $name] }
    set ::rowof($name) $r
    set ::state($name) idle
    incr row
}

classed frame .app.body.side.grow grow -height 1
classed label .app.body.side.foot muted -anchor w -justify left \
    -text "[expr {[llength $plugins] / 2}] plugins  ·  isolation: process"

# The main pane: the plugin, its Run button, the input, and the runs.
classed frame .app.body.main main
classed frame .app.body.main.head row
classed frame .app.body.main.head.text column
classed label .app.body.main.head.text.title h1 -anchor w
classed label .app.body.main.head.text.by muted -anchor w
classed frame .app.body.main.head.grow grow -height 1
classed button .app.body.main.head.run primary -text "Run plugin" -command {queue $::selected}

classed frame .app.body.main.input card
classed label .app.body.main.input.title section -text "INPUT TEXT" -anchor w
text .app.body.main.input.text -height 3 -wrap word -font TkFixedFont -borderwidth 0 -highlightthickness 0
.app.body.main.input.text insert end "the quick brown fox jumps over the lazy dog.\nthe dog sleeps, and the fox runs to the hills."

classed frame .app.body.main.runhead row
classed label .app.body.main.runhead.title section -text "RUNS" -anchor w
classed frame .app.body.main.runhead.grow grow -height 1
classed label .app.body.main.runhead.count muted -text "No runs yet"
classed frame .app.body.main.runs runs
classed frame .app.body.main.runs.empty empty
classed label .app.body.main.runs.empty.title strong -text "No runs yet"
classed label .app.body.main.runs.empty.hint muted -text "Pick a plugin and press Run plugin, or run all six."

# The inspector: the limits, the capabilities, and the last run of the
# plugin that the sidebar selects.
classed frame .app.body.insp inspector
set I .app.body.insp
classed label $I.head section -text "INSPECTOR" -anchor w
classed label $I.name strong -anchor w
classed label $I.id mono -anchor w
classed label $I.text muted -anchor w -justify left -wraplength 200
classed label $I.caphead section -text "CAPABILITIES" -anchor w
classed frame $I.caps chips
classed label $I.limhead section -text "LIMITS" -anchor w
foreach m {compute memory} label {"Compute units" "Memory"} {
    classed frame $I.$m row
    classed label $I.$m.l muted -text $label
    classed frame $I.$m.grow grow -height 1
    classed label $I.$m.v mono
    classed frame $I.${m}bar meter -height 6
    classed frame $I.${m}bar.fill fill
}
classed label $I.lasthead section -text "LAST RUN" -anchor w
foreach k {status time units} label {Status Time "Units used"} {
    classed frame $I.$k row
    classed label $I.$k.l muted -text $label
    classed frame $I.$k.grow grow -height 1
    classed label $I.$k.v strong
}
classed label $I.note muted -anchor w -justify left -wraplength 200 \
    -text "Each run is a child process in the sandbox of the system. A plugin never gets thread, so it cannot reach the window."

# The last run of each plugin: status, ms, units.
array set ::last {}

proc fmt_units {n} {
    if {$n >= 1000000} { return [format %.1fM [expr {$n / 1e6}]] }
    if {$n >= 1000} { return [format %.1fk [expr {$n / 1e3}]] }
    return $n
}

proc status_text {status} {
    dict get {idle Idle queued Queued running Running ok Done compute "Compute limit" memory "Memory limit" blocked Blocked error Error} $status
}

proc set_meter {bar frac level} {
    set frac [expr {max(0.0, min(1.0, $frac))}]
    if {$frac == 0} { place forget $bar.fill; return }
    place $bar.fill -x 0 -y 0 -relheight 1 -relwidth $frac
    ztk::class $bar.fill set fill {*}$level
}

proc select {name} {
    set ::selected $name
    foreach {n spec} $::plugins { ztk::class $::rowof($n) remove selected }
    ztk::class $::rowof($name) add selected
    set m .app.body.main.head.text
    $m.title configure -text [about $name name]
    $m.by configure -text "[about $name by]  ·  version [about $name version]  ·  $name"
    inspect
}

proc inspect {} {
    set name $::selected
    set I .app.body.insp
    set spec [dict get $::plugins $name]
    $I.name configure -text [about $name name]
    $I.id configure -text "$name  v[about $name version]"
    $I.text configure -text [about $name text]
    foreach w [winfo children $I.caps] { destroy $w }
    set caps [dict get $spec caps]
    if {$caps eq ""} {
        classed label $I.caps.none [list chip none] -text "none"
    }
    foreach c $caps { classed label $I.caps.$c chip -text $c }
    set limit [dict get $spec compute]
    lassign [expr {[info exists ::last($name)] ? $::last($name) : {idle 0 0}}] status ms units
    $I.compute.v configure -text "[fmt_units $units] / [fmt_units $limit]"
    set frac [expr {double($units) / $limit}]
    set_meter $I.computebar $frac [expr {$status eq "compute" ? "bad" : $frac > 0.75 ? "warn" : ""}]
    $I.memory.v configure -text [expr {$status eq "memory" ? "256 / 256 MiB" : "limit 256 MiB"}]
    set_meter $I.memorybar [expr {$status eq "memory" ? 1.0 : 0.0}] [expr {$status eq "memory" ? "bad" : ""}]
    $I.status.v configure -text [status_text $status]
    $I.time.v configure -text [expr {$status eq "idle" ? "-" : "$ms ms"}]
    $I.units.v configure -text [expr {$status eq "idle" ? "-" : [fmt_units $units]}]
}

proc show_state {name status} {
    set ::state($name) $status
    ztk::class $::rowof($name).dot set dot $status
}

# A card in the list of runs, the newest first. The list keeps 12 cards.
set ::nruns 0
proc add_run {name status units ms out} {
    set runs .app.body.main.runs
    if {[winfo exists $runs.empty]} { destroy $runs.empty }
    set n [incr ::nruns]
    set c [classed frame $runs.r$n [list card $status]]
    classed frame $c.top row
    classed label $c.top.icon [list icon small icon-[about $name color]] -text [about $name icon] -width 3
    classed label $c.top.name strong -text [about $name name]
    classed label $c.top.pill [list pill $status] -text [status_text $status]
    classed frame $c.top.grow grow -height 1
    classed label $c.top.metric mono -text "[fmt_units $units] units  ·  $ms ms"
    set lines [split [string trimright $out \n] \n]
    set shown [join [lrange $lines 0 2] \n]
    if {[llength $lines] > 3} { append shown "\n+ [expr {[llength $lines] - 3}] more lines" }
    classed label $c.detail detail -text $shown -anchor w -justify left -wraplength [detail_wrap]
    flex $c -order [expr {-$n}]
    set old [expr {$n - 12}]
    if {[winfo exists $runs.r$old]} { destroy $runs.r$old }
    set k [llength [winfo children $runs]]
    .app.body.main.runhead.count configure -text "$k [expr {$k == 1 ? {run} : {runs}}], newest first"
}

# The text of a card wraps at the width of the list of runs.
proc detail_wrap {} {
    expr {max(200, [winfo width .app.body.main.runs] - 26)}
}
bind .app.body.main.runs <Configure> {
    foreach c [winfo children .app.body.main.runs] {
        if {[winfo exists $c.detail]} { $c.detail configure -wraplength [detail_wrap] }
    }
}

proc clear_runs {} {
    foreach w [winfo children .app.body.main.runs] { destroy $w }
    set e [classed frame .app.body.main.runs.empty empty]
    classed label $e.title strong -text "No runs yet"
    classed label $e.hint muted -text "Pick a plugin and press Run plugin, or run all six."
    .app.body.main.runhead.count configure -text "No runs yet"
}

select title-case

# A timer of 50 ms counts the passes of the event loop while a plugin
# runs. The count goes up during a long run, because the run is in
# another process.
set ::ticks 0
proc tick {} {
    incr ::ticks
    set ::ticks_text "Event loop  ·  $::ticks ticks"
    set ::tick_id [after 50 tick]
}
tick

# ---- the runs ----

set ::queue {}
set ::current {}
proc queue {name} {
    lappend ::queue $name
    show_state $name queued
    if {$::current eq ""} { next_run }
}

proc next_run {} {
    if {![llength $::queue]} {
        set ::current {}
        if {$::demo} { finish }
        return
    }
    set ::queue [lassign $::queue name]
    set spec [dict get $::plugins $name]
    show_state $name running
    set ::t0 [clock milliseconds]
    ztcl::meter create run
    if {[catch {
        set t [thread::create -joinable -isolation process -caps [dict get $spec caps] \
            -compute [dict get $spec compute] -meter run]
        thread::send $t [readfile [file join $::here plugins $name.tcl]]
    } err]} {
        done $name error "start: $err"
        return
    }
    set ::current [list $name $t]
    # The result of `run` goes into ::result. An error of the script goes
    # to on_error.
    thread::send -async $t [list run [.app.body.main.input.text get 1.0 end-1c]] ::result
}

trace add variable ::result write {apply {args { done [lindex $::current 0] ok $::result }}}
thread::errorproc on_error
proc on_error {tid info} {
    lassign $::current name t
    if {$tid ne $t} { return }
    set msg [lindex [split $info \n] 0]
    set status error
    if {[string match "*compute limit reached*" $msg]} { set status compute }
    if {[string match "*too much memory*" $msg]} { set status memory }
    done $name $status $msg
}

proc done {name status out} {
    lassign $::current - t
    if {$t ne ""} {
        catch {thread::release $t}
        catch {thread::join $t}
    }
    set ms [expr {[clock milliseconds] - $::t0}]
    set units [dict get [ztcl::meter get run] units]
    ztcl::meter delete run
    # A plugin that ran to its end but met a wall of the sandbox.
    if {$status eq "ok" && [regexp {permission denied|invalid command name|no such file} $out]} {
        set status blocked
    }
    show_state $name $status
    set ::last($name) [list $status $ms $units]
    set line [string map {\n " | "} $out]
    add_run $name $status $units $ms $out
    if {$name eq $::selected} { inspect }
    puts "event: $name $status units=$units $line"
    set ::current {}
    after idle next_run
}

# The end of the demo: the timer stops, so the event loop has no more
# work and the script ends. ztk then writes --screenshot.
proc finish {} {
    after cancel $::tick_id
    puts "ticks: $::ticks"
    # The picture shows the plugin that met its compute limit.
    select spin
}

if {$demo} {
    after 100 {foreach {name spec} $::plugins { queue $name }}
}
