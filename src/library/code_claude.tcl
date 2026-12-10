# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The window of `ztk code claude`: Claude Code in the harness of the
# module ztcl::code::claude, with a panel of what it does.
#
# The harness runs Claude Code on a PTY in a thread and gives the new
# output bytes, the events of the transcript, and the status for each
# call of `take`. This script gives the bytes to a ztk::terminal, the
# keys of the terminal to `input`, and the size of the terminal in
# cells to `resize`. It adds each event to the state of the panel with
# `note`, and shows the state in ttk widgets. The words of argv go to
# `start`. src/main.zig turns on the capabilities of the harness.

package require ztcl::code::claude

namespace eval ::ztk::claude {
    variable h {}
    variable state {}
    variable pending ""
    variable status starting
    variable size {0 0}
    variable panel 1
    variable tools {}
}

ztk::style add {
    #side { padding: 10px 12px; }
    .head { font-weight: 700; }
    .title { font-size: 15px; font-weight: 700; }
    .muted { color: var(--muted); }
    .danger { color: var(--danger); }
    #status { padding: 3px 8px; color: var(--muted); border-top: 1px solid var(--border); }
}

# The widgets: the terminal on the left, the panel on the right, and the
# status bar at the bottom.
proc ::ztk::claude::build {} {
    wm title . "Claude Code"
    ztk::terminal .term -width 100 -height 32 -inputcommand ::ztk::claude::key
    set s [ttk::frame .side -width 300]
    grid propagate $s 0
    ttk::label $s.title -text "Claude Code"
    ttk::label $s.model -text ""
    ttk::label $s.state -text "state  starting"
    ttk::label $s.tokens -text "tokens 0 in · 0 out"
    ttk::label $s.cache -text "cache  0 read · 0 write"
    ttk::label $s.sandbox -text ""
    ttk::label $s.last -text "" -wraplength 270 -justify left
    ttk::label $s.taskhead -text "Tasks"
    ttk::treeview $s.tasks -show tree -height 4 -selectmode none
    ttk::label $s.filehead -text "Files"
    ttk::treeview $s.files -show tree -height 4 -selectmode none
    ttk::label $s.toolhead -text "Tools"
    ttk::treeview $s.tools -show tree -height 10 -selectmode browse
    foreach t [list $s.tasks $s.tools] {
        $t tag configure ok -foreground #16a34a
        $t tag configure fail -foreground #dc2626
        $t tag configure run -foreground #d97706
        $t tag configure dim -foreground #8e8e93
    }
    grid $s.title -sticky w
    grid $s.model -sticky w
    grid $s.state -sticky w -pady {6 0}
    grid $s.tokens -sticky w
    grid $s.cache -sticky w
    grid $s.sandbox -sticky w
    grid $s.last -sticky we -pady {6 0}
    grid $s.taskhead -sticky w -pady {10 2}
    grid $s.tasks -sticky nsew
    grid $s.filehead -sticky w -pady {10 2}
    grid $s.files -sticky nsew
    grid $s.toolhead -sticky w -pady {10 2}
    grid $s.tools -sticky nsew
    grid columnconfigure $s 0 -weight 1
    # Rows 8, 10, and 12 are the lists of the tasks, the files, and the
    # tools. The list of the tools gets the most room.
    grid rowconfigure $s {8 10} -weight 1
    grid rowconfigure $s 12 -weight 3
    ttk::label .status -text "starting"
    ttk::separator .sep -orient vertical
    grid .term .sep .side -sticky nsew
    grid .status - - -sticky we
    grid columnconfigure . 0 -weight 1
    grid rowconfigure . 0 -weight 1
    ztk::class $s.title add title
    foreach w [list $s.model $s.cache $s.last] {ztk::class $w add muted}
    foreach w [list $s.taskhead $s.filehead $s.toolhead] {ztk::class $w add head}
    bind .term <Configure> {after idle ::ztk::claude::sized}
    wm protocol . WM_DELETE_WINDOW ::ztk::claude::quit
    focus .term
}

# Keys and replies of the terminal. Ctrl-] shows or hides the panel, as
# in `ztcl code claude`. The PTY reads bytes, so the text goes as UTF-8.
proc ::ztk::claude::key {data} {
    variable h
    variable panel
    if {[string first \x1d $data] >= 0} {
        set panel [expr {!$panel}]
        if {$panel} {
            grid .sep -row 0 -column 1 -sticky ns
            grid .side -row 0 -column 2 -sticky nsew
        } else {
            grid remove .sep .side
        }
        set data [string map [list \x1d ""] $data]
    }
    if {$data ne "" && $h ne ""} {::ztcl::code::claude::input $h [encoding convertto utf-8 $data]}
}

# The terminal follows the size of its widget. Claude Code gets the new
# size in cells.
proc ::ztk::claude::sized {} {
    variable h
    variable size
    if {![winfo exists .term]} return
    set s [.term size]
    if {$s eq $size} return
    set size $s
    if {$h ne ""} {::ztcl::code::claude::resize $h {*}$s}
}

# Gets the result of one `take`, then asks again until Claude Code ends.
proc ::ztk::claude::took {r} {
    variable h
    variable pending
    variable state
    variable status
    if {![winfo exists .term]} return
    set out [dict get $r out]
    if {$out ne ""} {
        lassign [::ztcl::code::claude::tui::Utf8 $pending$out] text pending
        .term write $text
    }
    set events [dict get $r events]
    foreach e $events {set state [::ztcl::code::claude::note $state $e]}
    set changed [expr {[llength $events] > 0}]
    if {[dict get $r status] ne $status} {
        set status [dict get $r status]
        set changed 1
    }
    if {$changed} show
    if {$status in {running starting}} {
        ::ztcl::code::claude::take $h ::ztk::claude::took
    } elseif {[dict exists $h mcp_file] && [dict get $h mcp_file] ne ""} {
        # Claude Code ended: the MCP file of the session goes now, and
        # the window keeps its output until it closes.
        catch {file delete [dict get $h mcp_file]}
    }
}

# A path with the folder of the project left out.
proc ::ztk::claude::short {path} {
    variable h
    return [string map [list [dict get $h project]/ ""] $path]
}

# Shows the state of the panel and the status bar.
proc ::ztk::claude::show {} {
    variable h
    variable state
    variable status
    variable tools
    set p $state
    set c ::ztcl::code::claude::Count
    set s .side
    $s.model configure -text [dict get $p model]
    $s.state configure -text "state  [dict get $p state]"
    $s.tokens configure -text "tokens [$c [dict get $p in]] in · [$c [dict get $p out]] out"
    $s.cache configure -text "cache  [$c [dict get $p cache_read]] read · [$c [dict get $p cache_write]] write"
    $s.last configure -text [dict get $p last]
    # The tasks of TodoWrite.
    $s.tasks delete [$s.tasks children {}]
    foreach t [dict get $p todos] {
        lassign $t st text
        set mark [dict get {completed ✓ in_progress → pending ·} $st]
        $s.tasks insert {} end -text "$mark $text" -tags [dict get {completed ok in_progress run pending dim} $st]
    }
    $s.taskhead configure -text "Tasks ([llength [dict get $p todos]])"
    # The files of Edit and Write, the newest first.
    $s.files delete [$s.files children {}]
    foreach f [lreverse [dict get $p files]] {$s.files insert {} end -text [short $f]}
    $s.filehead configure -text "Files ([llength [dict get $p files]])"
    # The tools: a new row for each new call, and a new mark for each result.
    set seen {}
    foreach t [dict get $p tools] {
        lassign $t id name arg st
        dict set seen $id 1
        set text "[dict get {run ● ok ✓ fail ✗} $st] $name [short $arg]"
        if {[$s.tools exists $id]} {
            $s.tools item $id -text $text -tags $st
        } else {
            $s.tools insert {} end -id $id -text $text -tags $st
            $s.tools see $id
        }
    }
    foreach id [$s.tools children {}] {
        if {![dict exists $seen $id]} {$s.tools delete $id}
    }
    $s.toolhead configure -text "Tools ([llength [dict get $p tools]])"
    # The status bar: the level, the session, and the status of Claude Code.
    set line "[dict get $h isolation]"
    set sid [dict get $p session]
    if {$sid eq ""} {set sid [dict get $h session]}
    if {$sid ne ""} {append line " · session [string range $sid 0 7]"}
    append line " · $status · Ctrl-\] panel"
    .status configure -text $line
    if {$status ni {running starting}} {wm title . "Claude Code ($status)"}
}

proc ::ztk::claude::quit {} {
    variable h
    if {$h ne ""} {::ztcl::code::claude::stop $h}
    destroy .
}

# Starts the harness with the words of ARGS.
proc ::ztk::claude::main {args} {
    variable h
    variable state
    variable size
    build
    update idletasks
    set size [.term size]
    set state [::ztcl::code::claude::panelNew]
    # The window where Claude Code builds: a second ztk, `ztk
    # --mcp-window`, that Claude Code starts as an MCP server and talks to
    # on stdin and stdout. It has the tools of ztk::debug (tcl_eval,
    # ui_tree, ui_snapshot, ui_click, ...), so Claude Code makes widgets
    # in it and looks at them, and the user sees them live. Its file
    # commands stay in the project folder (--root). `-window 0` leaves it
    # out; the level vm has none yet, as a guest cannot start a program
    # of the host.
    set window 1
    set rest {}
    for {set i 0} {$i < [llength $args]} {incr i} {
        set w [lindex $args $i]
        if {$w eq "--"} {lappend rest {*}[lrange $args $i end]; break}
        if {$w eq "-window" && $i + 1 < [llength $args]} {
            set window [expr {!![lindex $args [incr i]]}]
            continue
        }
        if {$w eq "-isolation" && [lindex $args $i+1] eq "vm"} {set window 0}
        lappend rest $w
    }
    set args $rest
    if {$window} {
        set args [linsert $args 0 -mcp-server [list window [info nameofexecutable] [list --mcp-window --root [pwd]]]]
    }
    if {[catch {::ztcl::code::claude::start -size $size {*}$args} r]} {
        .term write "\x1b\[31mztk code claude: $r\x1b\[0m\r\n"
        .status configure -text "error: $r"
        return
    }
    set h $r
    set iso [dict get $h isolation]
    wm title . "Claude Code · $iso"
    set sb .side.sandbox
    switch -- $iso {
        process {$sb configure -text "sandbox: writes [llength [dict get $h write]] paths only"; ztk::class $sb add muted}
        vm {$sb configure -text "guest: project, state, net nat"; ztk::class $sb add muted}
        default {$sb configure -text "no sandbox: full user access"; ztk::class $sb add danger}
    }
    show
    ::ztcl::code::claude::take $h ::ztk::claude::took
}

::ztk::claude::main {*}$argv
