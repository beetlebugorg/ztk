# ztk::ios: the base class of each native object, and the events.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# src/native/command.zig loads the files of this folder in the order of
# its list when the backend has native views, and docs/commands/ios/ is
# the reference. Each object wraps one handle of the low-level command
# ztk::ios::_view. An object keeps the value of each option that it set,
# and cget reads the live value from UIKit for the options that the user
# changes: the text of a text field and the state of a switch. destroy
# frees the native view.

namespace eval ztk::ios {
    # The object of each handle, for the events of the views.
    variable objects
    array set objects {}
}

# Runs the event of a view: src/native/command.zig calls it for each native event.
proc ztk::ios::_event {handle kind} {
    variable objects
    if {[info exists objects($handle)]} {
        $objects($handle) _event $kind
    }
}

# The base class of each native object.
oo::class create ztk::ios::Object {
    variable H Opts Defaults Live
    # kind: the kind of ztk::ios::_view new. defaults: each option of the
    # class with its default. live: the options that cget reads from
    # UIKit. args: the options of the call, then extra words of new.
    constructor {kind defaults live args} {
        set Defaults $defaults
        set Live $live
        set Opts [dict create]
        set H [ztk::ios::_view new $kind {*}[my _newArgs]]
        set ::ztk::ios::objects($H) [self]
        if {[catch {my configure {*}$args} msg opts]} {
            # Free the view here: the object goes away with the error.
            catch {ztk::ios::_view destroy $H}
            unset -nocomplain ::ztk::ios::objects($H) H
            return -options $opts $msg
        }
    }
    destructor {
        if {[info exists H]} {
            catch {ztk::ios::_view destroy $H}
            unset -nocomplain ::ztk::ios::objects($H)
        }
    }
    # The extra words of `ztk::ios::_view new`.
    method _newArgs {} { return {} }
    method _handle {} { return $H }
    # configure ?-option? ?-option value ...?: as the configure of a Tk widget.
    method configure {args} {
        if {[llength $args] == 0} {
            set out {}
            foreach opt [lsort [dict keys $Defaults]] {
                lappend out [list $opt [dict get $Defaults $opt] [my cget $opt]]
            }
            return $out
        }
        if {[llength $args] == 1} {
            set opt [my _option [lindex $args 0]]
            return [list $opt [dict get $Defaults $opt] [my cget $opt]]
        }
        if {[llength $args] % 2} {
            return -code error -errorcode [list TK VALUE_MISSING] "value for \"[lindex $args end]\" missing"
        }
        foreach {opt value} $args {
            set opt [my _option $opt]
            if {$opt in {-accessory -items}} {
                # The backend reads one label or item on each line.
                ztk::ios::_view set $H [string range $opt 1 end] [join $value \n]
            } elseif {$opt ni {-command -changecommand -accessorycommand}} {
                ztk::ios::_view set $H [string range $opt 1 end] $value
            }
            dict set Opts $opt $value
        }
        return
    }
    method cget {opt} {
        set opt [my _option $opt]
        if {$opt in $Live} {
            return [ztk::ios::_view get $H [string range $opt 1 end]]
        }
        if {[dict exists $Opts $opt]} { return [dict get $Opts $opt] }
        return [dict get $Defaults $opt]
    }
    method _option {opt} {
        if {![dict exists $Defaults $opt]} {
            set names [lsort [dict keys $Defaults]]
            return -code error -errorcode [list TK LOOKUP OPTION $opt] \
                "unknown option \"$opt\": must be [join [lrange $names 0 end-1] {, }], or [lindex $names end]"
        }
        return $opt
    }
    # Runs -command (an action) or -changecommand (a change of text) with
    # the object appended.
    method _event {kind} {
        set opt [expr {$kind eq "changed" ? "-changecommand" : "-command"}]
        if {[dict exists $Opts $opt] && [dict get $Opts $opt] ne ""} {
            uplevel #0 [list {*}[dict get $Opts $opt] [self]]
        }
    }
    # A question of the view: a tap on a button of the row over the
    # keyboard runs -accessorycommand with the object and the label.
    method _query {what args} {
        if {$what eq "accessory" && [dict exists $Opts -accessorycommand] && [dict get $Opts -accessorycommand] ne ""} {
            set label [lindex [dict get $Opts -accessory] [lindex $args 0]]
            uplevel #0 [list {*}[dict get $Opts -accessorycommand] [self] $label]
        }
        return ""
    }
    # Sends the action of a control, as a tap does, and runs -command at
    # once, as the invoke of a Tk button does: a test needs no update. The
    # view changes as for a tap (a switch turns), and sends no event.
    method invoke {} {
        ztk::ios::_view send $H quiet
        my _event action
        return
    }
    # The methods with a leading underscore are for the other classes of
    # ztk::ios, and stay out of the reference. export follows the methods.
    export _handle _event _query
}
