# The window of the polyglot example: a Markdown note with its counts.
# Go reads and writes the file (go::open, go::save, go::files), Rust
# counts the text at each change (rust::stats), and both call back into
# the procedures of this script: app::loaded, app::status, app::stats.
# `ztk run` runs it in the project, and embed/main.go in the Go program.
# With the variable POLYGLOT_CHECK set, or the argument --check (for
# `ztk run`, which gives no variable of the environment), it runs a check
# of each language and prints one line for each, for tests/polyglot.sh.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval app {}
set app::check [expr {[info exists ::env(POLYGLOT_CHECK)] || [lindex $argv 0] eq "--check"}]
if {[lindex $argv 0] eq "--check"} { set argv [lrange $argv 1 end] }

wm title . "Polyglot: Tcl, Go, and Rust"

# The badge of each language: the window says which part did what.
array set app::color {Tcl #3f6fb0 Go #007d9c Rust #b7410e}
proc app::badge {w lang} {
    label $w -text $lang -foreground white -background $::app::color($lang) -padx 6 -pady 1 -font TkSmallCaptionFont
}

ttk::frame .bar -padding 6
ttk::label .bar.l -text "File"
ttk::entry .bar.path -width 30
ttk::button .bar.open -text "Open" -command app::open
ttk::button .bar.save -text "Save" -command app::save
app::badge .bar.go Go
pack .bar.l -side left
pack .bar.path -side left -fill x -expand 1 -padx 6
pack .bar.open .bar.save -side left -padx 2
pack .bar.go -side left -padx {6 0}

text .t -width 60 -height 14 -wrap word -undo 1

# The lines under the text: the window (Tcl), the counts (Rust), and the
# last file work or message (Go or Tcl).
ttk::frame .info -padding {6 4}
app::badge .info.tclb Tcl
ttk::label .info.tcl -text "draws this window and calls Go and Rust"
app::badge .info.rustb Rust
ttk::label .info.rust -text "no text yet"
app::badge .info.statusb Tcl
ttk::label .info.status -text "ready"
grid .info.tclb .info.tcl -sticky w -pady 2
grid .info.rustb .info.rust -sticky w -pady 2
grid .info.statusb .info.status -sticky w -pady 2
grid configure .info.tclb .info.rustb .info.statusb -sticky ew -padx {0 8}

pack .bar -fill x
pack .info -side bottom -fill x
pack .t -fill both -expand 1 -padx 6

# Called by Go after go::open: the text of the file.
proc app::loaded {path text} {
    .bar.path delete 0 end
    .bar.path insert 0 $path
    .t delete 1.0 end
    .t insert 1.0 $text
    .t edit reset
    app::status Go "read [app::count_of [string length $text] character] from [file tail $path]"
}

# Called by Go and by this script: the last file work or message, with
# the badge of the language that did it.
proc app::status {lang msg} {
    .info.statusb configure -text $lang -background $::app::color($lang)
    .info.status configure -text $msg
}

# "1 link", "2 links".
proc app::count_of {n word} {
    if {$n == 1} { return "1 $word" }
    return "$n ${word}s"
}

# Called by Rust after rust::stats: the counts of the text.
proc app::stats {words headings links code hash} {
    set parts {}
    foreach {n w} [list $words word $headings heading $links link $code line] {
        lappend parts [app::count_of $n $w]
    }
    lset parts end "[lindex $parts end] of code"
    .info.rust configure -text "[join $parts {, }], FNV-1a $hash"
}

proc app::open {} {
    set p [.bar.path get]
    if {$p eq ""} {
        set files [go::files .]
        if {[llength $files] == 0} { app::status Tcl "no .md file here"; return }
        set p [lindex $files 0]
    }
    if {[catch {go::open $p} err]} { app::status Go $err }
}

proc app::save {} {
    set p [.bar.path get]
    if {$p eq ""} { app::status Tcl "type a file name first"; return }
    if {[catch {go::save $p [.t get 1.0 end-1c]} err]} { app::status Go $err }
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

if {$app::check} {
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
    puts "save: [.info.statusb cget -text]: [.info.status cget -text]"
    .t delete 1.0 end
    .bar.path delete 0 end
    # With no file name, Open takes the first .md file of the folder.
    app::open
    update
    puts "open: [.info.statusb cget -text]: [.info.status cget -text]"
    puts "go files: [go::files .]"
    puts "tcl text: [string length [.t get 1.0 end-1c]] characters"
    puts "stats: [.info.rustb cget -text]: [.info.rust cget -text]"
    if {[info exists ::env(POLYGLOT_SHOT)]} {
        set png [ztk::snapshot .]
        set ch [open $::env(POLYGLOT_SHOT) wb]
        puts -nonewline $ch [binary decode base64 $png]
        close $ch
        set img [image create photo -data $png]
        puts "picture: scale [expr {[image width $img] / [winfo width .]}]"
    }
    exit 0
}
