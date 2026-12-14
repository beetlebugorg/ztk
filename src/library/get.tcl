# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# ztk::get NAME ?-command SCRIPT? (src/bundle/getjob.zig, ztk#1900): the
# download of a package of `ztk get` from a script. With -command, it
# returns at once and runs SCRIPT with `ok FOLDER` or `error TEXT` at the
# end. With no -command, it waits in the event loop and returns the
# folder of the package, or raises the error.

namespace eval ::ztk::priv::get {}

proc ::ztk::get {name args} {
    set cmd ""
    foreach {k v} $args {
        if {$k ne "-command" || [llength $args] != 2} {
            return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"ztk::get name ?-command script?\""
        }
        set cmd $v
    }
    set id [::ztk::priv::get_start $name]
    if {$cmd ne ""} {
        ::ztk::priv::get::poll $id $cmd
        return
    }
    set var ::ztk::priv::get::done$id
    ::ztk::priv::get::poll $id [list apply {{var how text} {set $var [list $how $text]}} $var]
    vwait $var
    lassign [set $var] how text
    unset $var
    if {$how eq "ok"} {return $text}
    return -code error -errorcode {ZTK GET FAILED} $text
}

proc ::ztk::priv::get::poll {id cmd} {
    set r [::ztk::priv::get_poll $id]
    if {$r eq "running"} {
        after 100 [list ::ztk::priv::get::poll $id $cmd]
        return
    }
    uplevel #0 [list {*}$cmd {*}$r]
}
