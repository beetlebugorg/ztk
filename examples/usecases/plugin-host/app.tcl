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
#! from a queue, so the table of events has the order of the clicks.
#!
#!   ztk --allow thread,meter,event --root DIR app.tcl ?-demo?
#!
#! DIR is the folder of this file. A plugin with `file` reads the files of
#! DIR only. -demo runs each plugin one time and then ends the script, so
#! `ztk --headless --screenshot` writes the picture.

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

proc readfile {path} {
    set f [open $path]
    set s [read $f]
    close $f
    return $s
}

# ---- the window ----

wm title . "Plugin Host"
ttk::frame .top -padding 8
ttk::label .top.title -text "Plugin Host" -font {TkHeadingFont 14 bold}
ttk::label .top.ticks -textvariable ::ticks_text
pack .top.title -side left
pack .top.ticks -side right -padx 8

ttk::panedwindow .pw -orient horizontal
ttk::frame .pw.left -padding 4
ttk::label .pw.left.l -text "Text"
text .pw.left.text -width 34 -height 7 -wrap word -font TkFixedFont
.pw.left.text insert end "the quick brown fox jumps over the lazy dog.\nthe dog sleeps, and the fox runs to the hills."
ttk::label .pw.left.rl -text "Result of the last good plugin"
text .pw.left.result -width 34 -height 9 -wrap word -font TkFixedFont
pack .pw.left.l -anchor w
pack .pw.left.text -fill both -expand 1
pack .pw.left.rl -anchor w -pady {6 0}
pack .pw.left.result -fill both -expand 1

ttk::frame .pw.right -padding 4
ttk::label .pw.right.l -text "Plugins (each run is an isolated thread)"
ttk::frame .pw.right.list
pack .pw.right.l -anchor w
pack .pw.right.list -fill x
set row 0
foreach {name spec} $plugins {
    set caps [dict get $spec caps]
    ttk::label .pw.right.list.n$row -text $name -width 12
    ttk::label .pw.right.list.c$row -text [expr {$caps eq "" ? "no caps" : $caps}] -width 14
    ttk::button .pw.right.list.b$row -text Run -command [list queue $name]
    ttk::label .pw.right.list.s$row -textvariable ::state($name) -width 22
    set ::state($name) idle
    grid .pw.right.list.n$row .pw.right.list.c$row .pw.right.list.b$row .pw.right.list.s$row -sticky w -padx 2 -pady 1
    incr row
}
ttk::button .pw.right.all -text "Run all" -command {foreach {name spec} $::plugins { queue $name }}
pack .pw.right.all -anchor w -pady 4
ttk::treeview .pw.right.log -columns {plugin status units ms detail} -show headings -height 8
foreach {c w} {plugin 90 status 70 units 80 ms 50 detail 320} {
    .pw.right.log heading $c -text $c
    .pw.right.log column $c -width $w -anchor w
}
pack .pw.right.log -fill both -expand 1
.pw add .pw.left -weight 1
.pw add .pw.right -weight 2
pack .top -fill x
pack .pw -fill both -expand 1
foreach {tag color} {ok #1a7f37 compute #b35900 memory #b35900 error #c0392b blocked #6a3fb5} {
    .pw.right.log tag configure $tag -foreground $color
}

# A timer of 50 ms counts the passes of the event loop while a plugin
# runs. The count goes up during a long run, because the run is in
# another process.
set ::ticks 0
proc tick {} {
    incr ::ticks
    set ::ticks_text "event loop ticks: $::ticks"
    set ::tick_id [after 50 tick]
}
tick

# ---- the runs ----

set ::queue {}
set ::current {}
proc queue {name} {
    lappend ::queue $name
    set ::state($name) queued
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
    set ::state($name) running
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
    thread::send -async $t [list run [.pw.left.text get 1.0 end-1c]] ::result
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
    set ::state($name) "$status, $ms ms"
    set line [string map {\n " | "} $out]
    .pw.right.log insert {} end -values [list $name $status $units $ms $line] -tags $status
    if {$status eq "ok"} {
        .pw.left.result delete 1.0 end
        .pw.left.result insert end $out
    }
    puts "event: $name $status units=$units $line"
    set ::current {}
    after idle next_run
}

# The end of the demo: the timer stops, so the event loop has no more
# work and the script ends. ztk then writes --screenshot.
proc finish {} {
    after cancel $::tick_id
    puts "ticks: $::ticks"
}

if {$demo} {
    after 100 {foreach {name spec} $::plugins { queue $name }}
}
