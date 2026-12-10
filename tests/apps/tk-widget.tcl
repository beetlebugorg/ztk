# Runs the widget demo of Tk 8.6.16 (library/demos/widget) and opens each
# of its demos with a click on its line in the text, as a person does.
# Each demo must open a toplevel with no error. The script closes each
# demo window before the next one.
# Use: ztk --headless --allow package,clock,event,env tests/apps/tk-widget.tcl SRC ?SHOTS?
# SRC is the folder of the Tk source release (tk8.6.16).
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

source [file join [file dirname [info script]] lib.tcl]
set src [lindex $argv 0]
set app::shots [lindex $argv 1]
set argv {}
set demos [file join $src library demos]
# The demo reads images of the Tk library (images/logo64.gif): the folder
# of the library of the release.
set ::tk_library [file join $src library]

app::try "the widget demo starts" {
    uplevel #0 [list source [file join $demos widget]]
}
update
app::check [winfo exists .t] "the text of the demo list exists"
app::shot . tk-widget
set ::app::opened 0
set names {}
foreach tag [.t tag names] {
    if {[string match demo-* $tag]} {lappend names [string range $tag 5 end]}
}
app::check [expr {[llength $names] >= 60}] "the list has [llength $names] demos"
# The demos with a known gap, and the issue of each. A known demo reports
# "known:" in place of a check, so the run shows a regression only.
set known {textpeer 249 dialog1 250 items 251}
app::answerDialogs
foreach name $names {
    chan puts stdout "demo: $name"
    set before [app::toplevels]
    set app::answered {}
    set first [lindex [.t tag ranges demo-$name] 0]
    # A demo can wait for its window (knightstour ends with
    # `tkwait window`): the click then returns only after the window is
    # gone. So a timer closes the new windows of a click that is still
    # not back after 2 seconds, and they count as windows that opened.
    set app::clicking $before
    set timer [after 2000 {
        if {[info exists app::clicking]} {
            foreach w [app::newToplevels $app::clicking] {
                # A dialog with a grab is for answerDialogs.
                if {[grab current] ne "" || [winfo class $w] eq "Dialog"} continue
                chan puts stdout "waits: $w"
                lappend app::answered $w
                destroy $w
            }
        }
    }]
    app::clickText .t "$first + 2 chars"
    after cancel $timer
    unset app::clicking
    update
    # A modal dialog closes before the click returns: the dialogs that
    # answerDialogs closed count as windows that opened.
    set new [concat [app::newToplevels $before] $app::answered]
    if {[dict exists $known $name]} {
        chan puts stdout "known: the demo $name, issue #[dict get $known $name]"
        set app::errors {}
    } else {
        app::check [expr {[llength $new] > 0}] "the demo $name opens a window ($new)"
        app::noErrors "the demo $name"
    }
    if {[llength $new] > 0} {incr ::app::opened}
    foreach w $new {destroy $w}
    update
}
chan puts stdout "demos that open: $::app::opened of [llength $names]"
app::done
