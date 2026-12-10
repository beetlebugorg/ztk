# The functions of the module `native` (native.wit) over the classes of
# ztk::ios and ztk::android (src/native/ios/).
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The proc ztk::wasm::native::NAME gets Tcl values: native-glue.tcl
# converts the core arguments and the enums (to the names of their
# cases, with `_` for `-`). Each function calls a class, a method, or a
# command of the namespace of the platform. No proc here makes or
# changes a native view itself.
#
# The host keeps a table of handles: a handle is a key of `obj`, and the
# value is the TclOO object of the view. A class frees an object of a
# closed screen, of an alert after a tap, and of a photo picker after a
# pick. `O` then finds no object and removes the handle.
#
# A callback of the module goes through `fire`, as an event of tk goes
# through ztk::wasm::event: a callback that fires while the module runs
# waits in the queue of host.tcl. A question of a list (`Ask`) needs its
# answer at once, so while the module runs it gets the default answer,
# and `Flush` reloads the list after the module returns.

namespace eval ztk::wasm::native {
    # The namespace of the classes: ios, android, or empty on a desktop.
    variable NS [expr {[namespace exists ::ztk::ios] ? "ios" : [namespace exists ::ztk::android] ? "android" : ""}]
    variable obj           ;# handle -> object
    array set obj {}
    variable next 1        ;# the next handle
    variable err ""        ;# the message of the last call that failed
    variable ev {action {}} ;# the event of the callback that runs: the kind and the words
    variable answer {}     ;# the answer of the question that runs
    variable cellobj ""    ;# the cell object of the question `cell` that runs
    variable reload {}     ;# the lists to reload after the module returns
    variable alerts        ;# handle of an alert before alert-show -> its options
    array set alerts {}
    variable ids {}        ;# the name of set-id -> the handle
    # The kinds that each platform does not have.
    variable lacks {ios {} android {tk_screen}}
}

# Writes the error of an import to the standard error and keeps it.
proc ztk::wasm::native::fail {name msg} {
    variable err $msg
    puts stderr "native.$name: $msg"
}

# The namespace of the classes, or an error on a platform with none.
proc ztk::wasm::native::Need {} {
    variable NS
    if {$NS eq ""} { error "no native screens on this platform" }
    return $NS
}

# The full name of a command or a class of the platform.
proc ztk::wasm::native::C {name} { return ::ztk::[Need]::$name }

# An error when the platform does not have the kind.
proc ztk::wasm::native::Has {kind} {
    if {![has $kind]} { error "[Need] has no view of the kind [string map {_ -} $kind]" }
}

# Gives a new handle to an object.
proc ztk::wasm::native::Add {o} {
    variable obj; variable next
    set h $next
    incr next
    set obj($h) $o
    return $h
}

# The object of a handle.
proc ztk::wasm::native::O {h} {
    variable obj
    if {[info exists obj($h)] && $obj($h) ne "" && [info object isa object $obj($h)]} {
        return $obj($h)
    }
    unset -nocomplain obj($h)
    error "no view with the handle $h"
}

# The Tcl option of a case of the enum opt: accessibility_label is
# -accessibilityLabel.
proc ztk::wasm::native::Opt {o} { return -[Camel $o] }
proc ztk::wasm::native::Camel {name} {
    set parts [split $name _]
    set s [lindex $parts 0]
    foreach p [lrange $parts 1 end] { append s [string toupper $p 0 0] }
    return $s
}

# Calls a callback of the module with an event of a native view.
proc ztk::wasm::native::fire {cb kind words} {
    variable ev
    if {$::ztk::wasm::depth > 0} {
        lappend ::ztk::wasm::queue [list -native $cb $kind $words]
        return
    }
    set ev [list $kind $words]
    ::ztk::wasm::Call app_event $cb
    return
}

# The script of -command and -changecommand: the class appends the object.
proc ztk::wasm::native::Cmd {cb kind args} { fire $cb $kind {} }
proc ztk::wasm::native::Accessory {cb o label} { fire $cb accessory [list $label] }
proc ztk::wasm::native::AlertDone {cb labels label} {
    fire $cb alert [list [lsearch -exact $labels $label] $label]
}
proc ztk::wasm::native::Picked {cb files} { fire $cb picked $files }

# Asks the source callback of a list a question, and gives the answer.
proc ztk::wasm::native::Ask {o cb kind words default} {
    variable answer; variable reload; variable ev
    if {$::ztk::wasm::depth > 0} {
        if {$o ni $reload} { lappend reload $o }
        return $default
    }
    # A question of the reload of Flush in Call comes after the module
    # answered, so each question keeps the answer of the one around it.
    set outer $answer
    set answer $default
    set ev [list $kind $words]
    try {
        ::ztk::wasm::Call app_event $cb
        return $answer
    } finally {
        set answer $outer
    }
}

# Reloads the lists that got a question while the module ran. host.tcl
# calls it after each return of the module.
proc ztk::wasm::native::Flush {} {
    variable reload
    while {[llength $reload]} {
        set reload [lassign $reload o]
        if {[info object isa object $o]} { $o reload }
    }
}

# The class of a list screen of a module: a subclass of ListScreen whose
# methods of the data source ask the source callback.
proc ztk::wasm::native::ListClass {} {
    set cls ::ztk::wasm::native::List
    if {[info object isa object $cls]} { return $cls }
    oo::class create $cls [string map [list @LIST@ [C ListScreen]] {
        superclass @LIST@
        variable Source
        constructor {source args} {
            set Source $source
            next {*}$args
        }
        method sections {} { ::ztk::wasm::native::Ask [self] $Source sections {} 1 }
        method rows {section} { ::ztk::wasm::native::Ask [self] $Source rows [list $section] 0 }
        method title {section} { ::ztk::wasm::native::Ask [self] $Source title [list $section] "" }
        method cell {section row cell} {
            set ::ztk::wasm::native::cellobj $cell
            try {
                ::ztk::wasm::native::Ask [self] $Source cell [list $section $row] ""
            } finally {
                set ::ztk::wasm::native::cellobj ""
            }
            return
        }
        method select {section row} { ::ztk::wasm::native::Ask [self] $Source select [list $section $row] ""; return }
        method actions {section row} { ::ztk::wasm::native::Ask [self] $Source actions [list $section $row] {} }
        method swiped {section row label} { ::ztk::wasm::native::Ask [self] $Source swiped [list $section $row $label] ""; return }
        method search {text} { ::ztk::wasm::native::Ask [self] $Source search [list $text] ""; return }
        method movable {section row} { ::ztk::wasm::native::Ask [self] $Source movable [list $section $row] 0 }
        method move {fs fr ts tr} { ::ztk::wasm::native::Ask [self] $Source move [list $fs $fr $ts $tr] ""; return }
    }]
    return $cls
}

# The object of the name of set-id, for a script that drives the app.
proc ztk::wasm::view {id} {
    return [ztk::wasm::native::O [dict get $::ztk::wasm::native::ids $id]]
}

# ---- The platform ----

proc ztk::wasm::native::platform {} {
    variable NS
    if {$NS eq ""} { return none }
    return $NS
}

proc ztk::wasm::native::has {k} {
    variable NS; variable lacks
    if {$NS eq ""} { return 0 }
    return [expr {$k ni [dict get $lacks $NS]}]
}

proc ztk::wasm::native::last_error {} {
    variable err
    return $err
}

proc ztk::wasm::native::result {} { return $::ztk::wasm::kept }

# ---- Screens ----

proc ztk::wasm::native::screen {title} { Add [[C Screen] new -title $title] }

proc ztk::wasm::native::list_screen {title style source} {
    Add [[ListClass] new $source -title $title -style [Camel $style]]
}

proc ztk::wasm::native::tk_screen {title} {
    Has tk_screen
    Add [[C TkScreen] new -title $title]
}

proc ztk::wasm::native::navigation {root} { Add [[C NavigationStack] new [O $root]] }
proc ztk::wasm::native::tabs {} { Add [[C TabScreen] new] }

proc ztk::wasm::native::tab_add {tabs child title symbol} {
    [O $tabs] add [O $child] -title $title -symbol $symbol
    return
}

proc ztk::wasm::native::show {v} { [C app] root [O $v] }
proc ztk::wasm::native::show_tk {} { [C app] root }
proc ztk::wasm::native::push {nav screen} { [O $nav] push [O $screen] }
proc ztk::wasm::native::pop {nav} { [O $nav] pop }

proc ztk::wasm::native::add {container k} {
    if {$k ni {label button switch text_field text_view date_picker stack}} {
        error "bad kind \"[string map {_ -} $k]\" for add: must be label, button, switch, text-field, text-view, date-picker, or stack"
    }
    Add [[O $container] add [string map {_ {}} $k]]
}

proc ztk::wasm::native::destroy {v} {
    variable obj; variable alerts
    if {[info exists alerts($v)]} {
        unset alerts($v) obj($v)
        return
    }
    [O $v] destroy
    unset -nocomplain obj($v)
}

proc ztk::wasm::native::set_id {v id} {
    variable ids
    O $v
    dict set ids $id $v
    return
}

# ---- Options ----

proc ztk::wasm::native::set_str {v o value} {
    if {$o eq "accessory"} { set value [split $value \n] }
    [O $v] configure [Opt $o] $value
}
proc ztk::wasm::native::set_int {v o value} { [O $v] configure [Opt $o] $value }
proc ztk::wasm::native::set_bool {v o value} { [O $v] configure [Opt $o] [expr {$value ? 1 : 0}] }

proc ztk::wasm::native::get_str {v o} {
    set value [[O $v] cget [Opt $o]]
    if {$o eq "accessory"} { return [join $value \n] }
    return $value
}
proc ztk::wasm::native::get_int {v o} {
    set value [[O $v] cget [Opt $o]]
    if {[string is integer -strict $value]} { return $value }
    return 0
}
proc ztk::wasm::native::get_bool {v o} { string is true -strict [[O $v] cget [Opt $o]] }

# ---- Callbacks ----

proc ztk::wasm::native::on_command {v cb} {
    [O $v] configure -command [list ::ztk::wasm::native::Cmd $cb action]
}
proc ztk::wasm::native::on_change {v cb} {
    [O $v] configure -changecommand [list ::ztk::wasm::native::Cmd $cb changed]
}
proc ztk::wasm::native::on_accessory {v cb} {
    [O $v] configure -accessorycommand [list ::ztk::wasm::native::Accessory $cb]
}
# The method `closed` of a screen runs before the class frees it.
proc ztk::wasm::native::on_close {v cb} {
    set o [O $v]
    if {![[C _isScreen] $o]} { error "view $v is not a screen" }
    oo::objdefine $o method closed {} [list ::ztk::wasm::native::fire $cb closed {}]
}

proc ztk::wasm::native::event_kind {} {
    variable ev
    return [lindex $ev 0]
}
proc ztk::wasm::native::event_count {} {
    variable ev
    return [llength [lindex $ev 1]]
}
proc ztk::wasm::native::event_int {index} {
    variable ev
    set w [lindex $ev 1 $index]
    if {[string is integer -strict $w]} { return $w }
    return 0
}
proc ztk::wasm::native::event_str {index} {
    variable ev
    return [lindex $ev 1 $index]
}

# ---- Lists ----

proc ztk::wasm::native::reload {l} { [O $l] reload }

proc ztk::wasm::native::cell_set {l f value} {
    variable cellobj
    O $l
    if {$cellobj eq ""} { error "cell-set is only for the answer of a question cell" }
    $cellobj configure -$f $value
}

proc ztk::wasm::native::answer_int {value} { variable answer $value }
proc ztk::wasm::native::answer_str {value} { variable answer $value }
proc ztk::wasm::native::answer_action {label destructive} {
    variable answer
    lappend answer [list $label [expr {$destructive ? "destructive" : "normal"}]]
    return
}

# ---- Text input ----

proc ztk::wasm::native::focus {v} { [O $v] focus }
proc ztk::wasm::native::blur {v} { [O $v] blur }

# ---- Alerts and photos ----

# An alert is a set of options until alert-show makes its object.
proc ztk::wasm::native::alert {title message sheet} {
    variable alerts
    Need
    set h [Add ""]
    set alerts($h) [dict create -title $title -message $message -style [expr {$sheet ? "sheet" : "alert"}] -buttons {}]
    return $h
}

proc ztk::wasm::native::alert_button {a label role} {
    variable alerts
    if {![info exists alerts($a)]} { error "no alert with the handle $a before alert-show" }
    dict lappend alerts($a) -buttons [list $label $role]
    return
}

proc ztk::wasm::native::alert_show {a cb} {
    variable alerts; variable obj
    if {![info exists alerts($a)]} { error "no alert with the handle $a before alert-show" }
    set opts $alerts($a)
    set labels {}
    foreach b [dict get $opts -buttons] { lappend labels [lindex $b 0] }
    set o [[C alert] {*}$opts -command [list ::ztk::wasm::native::AlertDone $cb $labels]]
    unset alerts($a)
    set obj($a) $o
    return
}

proc ztk::wasm::native::photos {limit filter format cb} {
    Has photos
    Add [[C photos] -limit $limit -filter $filter -format $format -command [list ::ztk::wasm::native::Picked $cb]]
}
