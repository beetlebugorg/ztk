# The test of the Workshop with only the capabilities of the board:
# clock, event, socket, and channels, with no file, exec, or env. The
# store is a fake tclos::store in memory, as the board gives it. A call
# of the model goes through ztcl::ai with the key of the settings of the
# store, and with no other key. The flow is the first boot: the setup,
# the key, the models, the first prompt, the grant, a run that keeps the
# program in the store, and a second run from the store.
# Run: tests/workshop-pi.sh (a bundle: the ztk program always adds file)
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set fails 0
proc check {name got want} {
    if {$got ne $want} { puts "FAIL $name: got [list $got], want [list $want]"; incr ::fails } else { puts "ok   $name" }
}
proc wait {ms} { after $ms {set ::w 1}; vwait ::w }

check no-file [catch {file mkdir [file join [pwd] .workshop-pi-no]}] 1
check no-env [catch {set ::env(HOME)}] 1
check no-exec [catch {exec true}] 1

# tclos::store of the board: names, get, put, and delete on a dict.
namespace eval ::tclos {}
set ::store {}
proc ::tclos::store {sub args} {
    switch -- $sub {
        names {
            set out {}
            foreach k [dict keys $::store] { if {[string match "[lindex $args 0]*" $k]} { lappend out $k } }
            return $out
        }
        get {
            if {![dict exists $::store [lindex $args 0]]} { return -code error "no such entry" }
            return [dict get $::store [lindex $args 0]]
        }
        put { dict set ::store [lindex $args 0] [lindex $args 1]; return }
        delete { dict unset ::store [lindex $args 0]; return }
    }
}

set here [file dirname [file normalize [info script]]]
set argv {}
# In the bundle the folder of the Workshop is next to this script.
set main [file join $here workshop main.tcl]
if {![file exists $main]} { set main [file join $here .. examples workshop main.tcl] }
source $main
wm geometry . 800x480
update

# The calls of the model: each one gives the key that it had.
set ::keys {}
# The program keeps a note in its store and reads it back.
set ::program {set f [open notes/a.txt w]
puts -nonewline $f "dot é"
close $f
set f [open notes/a.txt]
set t [read $f]
close $f
set ::out [list $t [glob notes/*] [file exists notes/a.txt] [file size notes/a.txt] [catch {open ../../settings}] [catch {open /etc/passwd}]]
label .l -text $t
pack .l}
proc ::ztcl::ai::models {args} { lappend ::keys [dict get $args -key]; return {model-a model-b} }
proc ::ztcl::ai::stream {args} {
    set o [lrange $args 0 end-1]
    lappend ::keys [dict get $o -key]
    set cb [dict get $o -command]
    set text "Here it is.\n```json\n{\"name\":\"dot\",\"services\":{\"display\":{},\"store\":{}}}\n```\n```tcl\n$::program\n```"
    after 0 [list {*}$cb text $text]
    after 0 [list {*}$cb done $text]
    return
}

check first-screen $::workshop::ui::screen setup
.setup.key insert 0 sk-board-key
::workshop::ui::saveSetup
check models [.setup.model cget -values] {model-a model-b}
.setup.model set model-b
::workshop::ui::saveSetup
check chat $::workshop::ui::screen chat
check first-prompt [string trim [.chat.log get 1.0 end]] "What do you want to build?"
check key-field-empty [.setup.key get] ""
check key-in-store [dict get $::store settings] [dict get $::store settings]
check key-stored [string match *sk-board-key* [encoding convertfrom utf-8 [dict get $::store settings]]] 1

set ::workshop::run::trial_ms 200
.chat.in.e insert 0 "a dot"
::workshop::ui::send
wait 300
check grant $::workshop::ui::screen grant
::workshop::ui::grantDone 1
wait 500
check kept [::workshop::store::good dot] 1
check run-screen $::workshop::ui::screen run
set c [::workshop::run::running]
check child-window [$c eval {list [winfo ismapped .l] [.l cget -text]}] [list 1 "dot é"]
check child-store [$c eval {set ::out}] [list "dot é" notes/a.txt 1 6 1 1]
check data-key [encoding convertfrom utf-8 [dict get $::store programs/dot/data/notes/a.txt]] "dot é"
check program-in-store [expr {"programs/dot/v1/main.tcl" in [dict keys $::store]}] 1
check keys $::keys {sk-board-key sk-board-key}

# The saved program runs again from the store, with no call of the
# model, as after a restart of the board.
::workshop::ui::stopRun
::workshop::run::stop
array unset ::workshop::run::state
.programs.l selection clear 0 end
.programs.l selection set 0
check listed [::workshop::ui::selected] dot
::workshop::ui::runSelected
wait 300
set c [::workshop::run::running]
check rerun-window [$c eval {.l cget -text}] "dot é"
check rerun-no-model [llength $::keys] 2
::workshop::ui::stopRun

if {$fails} { puts "$fails failed"; exit 1 }
puts "all passed"
exit 0
