# SPDX-License-Identifier: BSD-2-Clause
#! Log Dashboard: a ztk window that follows a log file, as `tail -f` does,
#! with filters and a live chart.
#!
#! A timer reads the new lines of the file each 250 ms. The read is
#! non-blocking: `gets` gives -1 at the end of the data, and the next tick
#! reads again from the same place. A file that gets shorter is a new
#! file (a rotation), and the app reads it again from the start.
#!
#! Each line is TIME LEVEL SERVICE MESSAGE. The app counts the lines of
#! each level in buckets of one second of log time, and the canvas draws
#! the last 60 buckets as stacked bars. The text view shows the last 400
#! lines that pass the filters: the level switches and a regular
#! expression. The counts use the time of the log, so the chart of a file
#! is the same in each run.
#!
#!   ztk --root DIR app.tcl FILE ?-shot? ?-for MS? ?-match RE? ?-hide LEVELS?
#!
#! ztk turns on file, channels, and clock. With --root DIR the file
#! commands reach only DIR. -shot reads the file once, draws, and ends
#! the script with no timer.

lassign $argv path
set shot [expr {"-shot" in $argv}]
# -for MS follows the file for MS ms of real time, then stops the timer,
# for a headless test of a live log.
set for_ms 0
if {[set i [lsearch $argv -for]] >= 0} { set for_ms [lindex $argv $i+1] }
set rotations 0
set levels {ERROR WARN INFO DEBUG}
array set color {ERROR #d64545 WARN #e0a030 INFO #3b82c4 DEBUG #9aa5b1}
foreach lv $levels { set show($lv) 1; set total($lv) 0 }
set show(DEBUG) 0
set pattern ""
if {[set i [lsearch $argv -match]] >= 0} { set pattern [lindex $argv $i+1] }
if {[set i [lsearch $argv -hide]] >= 0} {
    foreach lv [split [lindex $argv $i+1] ,] { set show($lv) 0 }
}
set paused 0
# The buckets: sec(TIME) marks each second of log time, and
# cnt(TIME,LEVEL) counts its lines.
array set sec {}
array set cnt {}
set kept {}               ;# the last lines, each {level text}
set offset 0

# ---- the window ----

wm title . "Log Dashboard"
ttk::frame .top -padding {8 6}
ttk::label .top.title -text "Log Dashboard" -font {TkHeadingFont 14 bold}
ttk::label .top.file -textvariable ::file_text
pack .top.title -side left
pack .top.file -side right
set ::file_text [file tail $path]

ttk::frame .stats -padding {8 0}
foreach lv $levels {
    set w .stats.[string tolower $lv]
    label $w -textvariable ::stat_text($lv) -foreground $color($lv) -font {TkDefaultFont 11 bold} -padx 10
    pack $w -side left
}
ttk::label .stats.rate -textvariable ::rate_text
pack .stats.rate -side right

canvas .chart -width 760 -height 170 -background #fbfcfe -highlightthickness 0

ttk::frame .filters -padding {8 4}
foreach lv $levels {
    set w .filters.[string tolower $lv]
    ttk::checkbutton $w -text $lv -variable ::show($lv) -command {refilter; draw}
    pack $w -side left
}
ttk::label .filters.l -text "  match:"
ttk::entry .filters.re -textvariable ::pattern -width 24
ttk::button .filters.pause -text Pause -command toggle_pause
pack .filters.l .filters.re -side left
pack .filters.pause -side right
bind .filters.re <KeyRelease> refilter

text .lines -height 12 -width 100 -font TkFixedFont -wrap none -background #ffffff
foreach lv $levels { .lines tag configure $lv -foreground $color($lv) }

pack .top -fill x
pack .stats -fill x
pack .chart -fill x -padx 8 -pady 4
pack .filters -fill x
pack .lines -fill both -expand 1 -padx 8 -pady {0 8}

proc toggle_pause {} {
    set ::paused [expr {!$::paused}]
    .filters.pause configure -text [expr {$::paused ? "Resume" : "Pause"}]
}

# ---- the file ----

proc open_log {} {
    set ::chan [open $::path r]
    fconfigure $::chan -blocking 0
    set ::offset 0
}

proc read_new {} {
    if {[file exists $::path] && [file size $::path] < $::offset} {
        # The file got shorter: a rotation. Read the new file.
        close $::chan
        open_log
        incr ::rotations
    }
    set n 0
    set fresh {}
    while {[gets $::chan line] >= 0} {
        incr ::offset [expr {[string length $line] + 1}]
        set lv [add_line $line]
        if {$lv ne "" && [passes $lv $line]} {
            lappend fresh $lv $line
            # Keep only the last 400 lines of a large read.
            if {[llength $fresh] > 1600} { set fresh [lrange $fresh end-799 end] }
        }
        incr n
    }
    # The text view gets only the last 400 new lines that pass the
    # filters, in one batch.
    foreach {lv line} [lrange $fresh end-799 end] { show_line $lv $line }
    return $n
}

proc add_line {line} {
    if {![regexp {^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d) +(\w+) +(\S+) +(.*)$} $line -> ts lv svc msg]} { return "" }
    if {![info exists ::total($lv)]} { return "" }
    incr ::total($lv)
    set ::sec($ts) 1
    incr ::cnt($ts,$lv)
    lappend ::kept [list $lv $line]
    if {[llength $::kept] > 4000} { set ::kept [lrange $::kept end-1999 end] }
    return $lv
}

proc passes {lv line} {
    if {!$::show($lv)} { return 0 }
    if {$::pattern ne "" && [catch {regexp -- $::pattern $line} m] == 0 && !$m} { return 0 }
    return 1
}

proc show_line {lv line} {
    if {$::paused} return
    .lines insert end $line\n $lv
    set n [expr {int([.lines index end]) - 1}]
    if {$n > 400} { .lines delete 1.0 [expr {$n - 400}].0 }
    .lines see end
}

proc refilter {} {
    .lines delete 1.0 end
    set out {}
    foreach item [lreverse $::kept] {
        lassign $item lv line
        if {[passes $lv $line]} {
            lappend out $item
            if {[llength $out] >= 400} break
        }
    }
    foreach item [lreverse $out] { .lines insert end [lindex $item 1]\n [lindex $item 0] }
    .lines see end
}

# ---- the chart ----

proc draw {} {
    set c .chart
    $c delete all
    set w [winfo width $c]
    if {$w < 100} { set w [$c cget -width] }
    set h [$c cget -height]
    set keys [lrange [lsort [array names ::sec]] end-59 end]
    set max 1
    foreach k $keys {
        set s 0
        foreach lv $::levels { if {$::show($lv) && [info exists ::cnt($k,$lv)]} { incr s $::cnt($k,$lv) } }
        if {$s > $max} { set max $s }
    }
    set left 36
    set bw [expr {($w - $left - 8) / 60.0}]
    set base [expr {$h - 18}]
    set scale [expr {($base - 8.0) / $max}]
    $c create line $left $base [expr {$w - 8}] $base -fill #c8ced6
    $c create text [expr {$left - 4}] 8 -text $max -anchor ne -fill #667
    $c create text [expr {$left - 4}] $base -text 0 -anchor e -fill #667
    set x $left
    foreach k $keys {
        set y $base
        foreach lv {DEBUG INFO WARN ERROR} {
            set n [expr {[info exists ::cnt($k,$lv)] ? $::cnt($k,$lv) : 0}]
            if {$n == 0 || !$::show($lv)} continue
            set y2 [expr {$y - $n * $scale}]
            $c create rectangle $x $y2 [expr {$x + $bw - 1}] $y -fill $::color($lv) -outline ""
            set y $y2
        }
        set x [expr {$x + $bw}]
    }
    if {[llength $keys]} {
        $c create text $left [expr {$h - 2}] -text [string range [lindex $keys 0] 11 end] -anchor sw -fill #667
        $c create text [expr {$w - 8}] [expr {$h - 2}] -text [string range [lindex $keys end] 11 end] -anchor se -fill #667
    }
    foreach lv $::levels { set ::stat_text($lv) "$lv $::total($lv)" }
    set last [lindex $keys end]
    set n 0
    foreach lv $::levels { if {[info exists ::cnt($last,$lv)]} { incr n $::cnt($last,$lv) } }
    set ::rate_text "last second of the log: $n lines"
}

proc tick {} {
    if {[read_new] > 0} { draw }
    if {$::for_ms > 0 && [clock milliseconds] - $::t_start >= $::for_ms} {
        report
        return
    }
    after 250 tick
}

proc report {} {
    puts "lines: [join [lmap lv $::levels {set x "$lv=$::total($lv)"}] { }]"
    puts "read: [expr {$::total(ERROR) + $::total(WARN) + $::total(INFO) + $::total(DEBUG)}] rotations: $::rotations"
    puts "buckets: [array size ::sec]"
    puts "shown: [expr {int([.lines index end]) - 2}]"
}

set t_start [clock milliseconds]
open_log
read_new
update
draw
# With -shot the script ends here with no timer, so a headless run ends
# and ztk writes --screenshot.
if {$shot} {
    report
    return
}
after 250 tick
