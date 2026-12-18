# The client of the model. The Workshop calls ztcl::ai::send; until the
# package ztcl::ai is in ztcl, this file gives a stub with the same
# signature. A test sets ::workshop::ai::fake to a command prefix that
# gets the messages and gives the answer.
#
#   ztcl::ai::send -key K -model M -system S MESSAGES
#   ztcl::ai::stream -key K -model M -system S -command CB MESSAGES
#
#   ztcl::ai::models -key K     the names of the models of the key
#
# MESSAGES is a list of dicts with the keys role (user or assistant)
# and content. stream calls CB with: text CHUNK, then done FULLTEXT, or
# error MSG.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::ai {
    variable fake ""
    # A test sets the list that models gives.
    variable fake_models ""
}

if {[catch {package require ztcl::ai}]} {
    namespace eval ::ztcl::ai {}

    proc ::ztcl::ai::Opts {argl} {
        set o [dict create -key "" -model "" -system "" -command ""]
        while {[llength $argl] > 1 && [string match -* [lindex $argl 0]]} {
            set k [lindex $argl 0]
            if {![dict exists $o $k]} { return -code error "bad option \"$k\": must be -key, -model, -system, or -command" }
            dict set o $k [lindex $argl 1]
            set argl [lrange $argl 2 end]
        }
        if {[llength $argl] != 1} { return -code error "wrong # args: should be \"ztcl::ai::send ?-option value ...? messages\"" }
        dict set o messages [lindex $argl 0]
        return $o
    }

    proc ::ztcl::ai::send {args} {
        set o [Opts $args]
        if {$::workshop::ai::fake eq ""} {
            return -code error -errorcode {AI NOCLIENT} "no client of the model: the package ztcl::ai is not in this build"
        }
        return [uplevel #0 [list {*}$::workshop::ai::fake [dict get $o messages]]]
    }

    proc ::ztcl::ai::models {args} {
        if {[llength $args] != 2 || [lindex $args 0] ne "-key"} { return -code error "wrong # args: should be \"ztcl::ai::models -key key\"" }
        if {$::workshop::ai::fake_models eq ""} {
            return -code error -errorcode {AI NOCLIENT} "no client of the model: the package ztcl::ai is not in this build"
        }
        return $::workshop::ai::fake_models
    }

    # The stub sends the whole answer as one chunk, after the event loop
    # runs, as a stream does.
    proc ::ztcl::ai::stream {args} {
        set o [Opts $args]
        set cb [dict get $o -command]
        variable seq
        if {![info exists seq]} { set seq 0 }
        set id ai[incr seq]
        variable live
        set live($id) [after 0 [list ::ztcl::ai::StreamNow $o $cb]]
        return $id
    }

    proc ::ztcl::ai::cancel {id} {
        variable live
        if {![info exists live($id)]} { return -code error -errorcode {AI USAGE} "no stream \"$id\"" }
        after cancel $live($id)
        unset live($id)
        return
    }

    proc ::ztcl::ai::StreamNow {o cb} {
        if {[catch {send -key [dict get $o -key] -model [dict get $o -model] -system [dict get $o -system] [dict get $o messages]} text opts]} {
            uplevel #0 [list {*}$cb error [dict get $opts -errorcode] $text]
            return
        }
        foreach chunk [regexp -all -inline {(?s).{1,64}} $text] {
            uplevel #0 [list {*}$cb text $chunk]
        }
        uplevel #0 [list {*}$cb done $text]
    }
}
