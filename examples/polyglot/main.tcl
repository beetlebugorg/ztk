# The window of the polyglot example: a Markdown note with its counts.
# Go reads and writes the file (go::open, go::save, go::files), Rust
# counts the text at each change (rust::stats), and both call back into
# the procedures of this script: app::loaded, app::status, app::stats.
# main.go runs it. With the variable POLYGLOT_CHECK set, it runs a check
# of each language and prints one line for each, for tests/polyglot.sh.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval app {}

wm title . "Polyglot: Tcl, Go, and Rust"

ttk::frame .bar -padding 6
ttk::label .bar.l -text "File"
ttk::entry .bar.path -width 36
ttk::button .bar.open -text "Open (Go)" -command app::open
ttk::button .bar.save -text "Save (Go)" -command app::save
pack .bar.l -side left
pack .bar.path -side left -fill x -expand 1 -padx 6
pack .bar.open .bar.save -side left -padx 2

text .t -width 60 -height 16 -wrap word -undo 1
ttk::label .stats -padding {8 4} -text "Rust: no text"
ttk::label .status -padding {8 4} -text "Tcl: ready"

pack .bar -fill x
pack .status -side bottom -fill x
pack .stats -side bottom -fill x
pack .t -fill both -expand 1 -padx 6

# Called by Go after go::open: the text of the file.
proc app::loaded {path text} {
    .bar.path delete 0 end
    .bar.path insert 0 $path
    .t delete 1.0 end
    .t insert 1.0 $text
    .t edit reset
    app::status "Go read [string length $text] characters from [file tail $path]"
}

# Called by Go and by this script: a line in the status bar.
proc app::status {msg} {
    .status configure -text $msg
}

# Called by Rust after rust::stats: the counts of the text.
proc app::stats {words headings links code hash} {
    .stats configure -text "Rust: $words words, $headings headings, $links links, $code lines of code, FNV-1a $hash"
}

proc app::open {} {
    set p [.bar.path get]
    if {$p eq ""} {
        set files [go::files .]
        if {[llength $files] == 0} { app::status "Tcl: no .md file here"; return }
        set p [lindex $files 0]
    }
    if {[catch {go::open $p} err]} { app::status "Go: $err" }
}

proc app::save {} {
    set p [.bar.path get]
    if {$p eq ""} { app::status "Tcl: type a file name first"; return }
    if {[catch {go::save $p [.t get 1.0 end-1c]} err]} { app::status "Go: $err" }
}

# Each change of the text asks Rust for the counts, at the next idle time.
bind .t <<Modified>> {
    if {[.t edit modified]} {
        .t edit modified 0
        after cancel app::count
        after idle app::count
    }
}
proc app::count {} { rust::stats [.t get 1.0 end-1c] }

if {[llength $argv]} {
    .bar.path insert 0 [lindex $argv 0]
    app::open
} else {
    .t insert 1.0 "# A note\n\nType Markdown here. Rust counts it at each change.\n"
}

if {[info exists ::env(POLYGLOT_CHECK)]} {
    # tests/polyglot.sh starts the program in an empty folder. The file
    # name is short, so a picture of the window has no path of the machine.
    set f note.md
    if {[info exists ::env(POLYGLOT_SCHEME)]} { ztk::style scheme $::env(POLYGLOT_SCHEME) }
    .bar.path delete 0 end
    .bar.path insert 0 $f
    .t delete 1.0 end
    .t insert 1.0 "# Title\n\nSome \[link\](x) and more.\n\n```\ncode 1\ncode 2\n```\n## End\n"
    app::save
    update
    puts "go save: [.status cget -text]"
    .t delete 1.0 end
    .bar.path delete 0 end
    # With no file name, Open takes the first .md file of the folder.
    app::open
    update
    puts "go open: [.status cget -text]"
    puts "go files: [go::files .]"
    puts "tcl text: [string length [.t get 1.0 end-1c]] characters"
    puts "rust stats: [.stats cget -text]"
    if {[info exists ::env(POLYGLOT_SHOT)]} {
        set png [ztk::snapshot .]
        set ch [open $::env(POLYGLOT_SHOT) wb]
        puts -nonewline $ch [binary decode base64 $png]
        close $ch
    }
    exit 0
}
