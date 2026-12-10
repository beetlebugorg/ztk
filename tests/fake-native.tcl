# The native UI of an app on a desktop: ztk --headless --fake-native ios
# or android runs this script with the fake native views of the headless
# backend (ztk#918). It drives the classes with their invoke methods, as
# the tests of a Simulator or an emulator do, and prints one line for each
# check, then "done N failures".
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set ns [expr {[namespace exists ::ztk::ios] ? "ios" : "android"}]
set other [expr {$ns eq "ios" ? "android" : "ios"}]
set failures 0
proc check {name script want} {
    if {[catch {uplevel #0 $script} got]} {
        puts "FAIL $name: error $got"
        incr ::failures
    } elseif {$got ne $want} {
        puts "FAIL $name: got {$got}, want {$want}"
        incr ::failures
    } else {
        puts "ok $name"
    }
}

check namespace {namespace exists ::ztk::$other} 0
check platform {expr {[tk windowingsystem] ne ""}} 1

# A form in a navigation stack.
# The body of oo::define sees no global variable, so the superclass
# comes first.
oo::class create Form
oo::define Form superclass ztk::${ns}::Screen
oo::define Form {
    variable saved
    constructor {} {
        next -title Card
        my add label -text Name
        my add textfield -placeholder Ada -keyboard text
        my add switch -on 1
        my add segmented -items {Raw Graded} -selected 0
        my add button -text Save -command [list [self] save]
    }
    method save {button} { set saved [$button cget -text] }
    method saved {} { return $saved }
}
set form [Form new]
set nav [ztk::${ns}::NavigationStack new $form]
ztk::${ns}::app root $nav
check title {$form cget -title} Card
check views {llength [$form views]} 5
lassign [$form views] label field toggle seg save
$save invoke
update
check button {$form saved} Save
$toggle invoke
update
check switch {$toggle cget -on} 0
$field configure -text Grace
check textfield {$field cget -text} Grace
$seg invoke 1
update
check segmented {$seg cget -selected} 1

# A list: the fake asks the data source as a table view does.
oo::class create Plants
oo::define Plants superclass ztk::${ns}::ListScreen
oo::define Plants {
    variable items picked
    constructor {} {
        set items {Basil Mint Sage}
        set picked {}
        next -title Plants
    }
    method rows {section} { llength $items }
    method cell {section row cell} { $cell configure -text [lindex $items $row] }
    method select {section row} { set picked [lindex $items $row] }
    method picked {} { return $picked }
    method plant {name} {
        lappend items $name
        my insertRows 0 [list [expr {[llength $items] - 1}]]
    }
}
set plants [Plants new]
$form push $plants
check pushed {llength [$nav screens]} 2
$plants reload
$plants invoke 0 2
check select {$plants picked} Sage
$plants plant Dill
$plants invoke 0 3
check insert {$plants picked} Dill

# Back: the screen gets closed, and goes away.
oo::define Plants method closed {} { set ::closed 1 }
$plants pop
update
check closed {set ::closed} 1
check popped {llength [$nav screens]} 1

# Keep the screen awake (ztk#2148): off at the start, as Tk options.
check keepawake-default {ztk::${ns}::app cget -keepawake} 0
ztk::${ns}::app configure -keepawake yes
check keepawake-on {ztk::${ns}::app cget -keepawake} 1
check keepawake-prefix {ztk::${ns}::app cget -keep} 1
check keepawake-spec {ztk::${ns}::app configure -keepawake} {-keepawake keepAwake KeepAwake 0 1}
check keepawake-all {llength [ztk::${ns}::app configure]} 1
ztk::${ns}::app configure -keepawake 0
check keepawake-off {ztk::${ns}::app cget -keepawake} 0
check keepawake-bad {catch {ztk::${ns}::app configure -keepawake maybe} m; set m} {expected boolean value but got "maybe"}
check keepawake-option {catch {ztk::${ns}::app cget -bright} m; set m} {unknown option "-bright"}
check app-sub {catch {ztk::${ns}::app hide} m; set m} {unknown or ambiguous subcommand "hide": must be cget, configure, or root}

# An error of the view comes back as a Tcl error.
check bad-kind {catch {$form add dial}} 1
puts "done $failures failures"
exit [expr {$failures > 0}]
