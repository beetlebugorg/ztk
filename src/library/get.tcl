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

# ztk::webview::offerCodecs W TYPE: the offer of the package
# chromium-codecs, for a binding of <<WebviewCodecs>>:
#   bind .w <<WebviewCodecs>> {ztk::webview::offerCodecs %W %d}
# It asks once for each run of the app, downloads the package with a
# progress window, and says that the next start uses it. It returns
# asked, installed, or skipped.
namespace eval ::ztk::webview {}
namespace eval ::ztk::priv::codecs {variable asked 0}

proc ::ztk::webview::offerCodecs {w type} {
    upvar #0 ::ztk::priv::codecs::asked asked
    if {$asked} {return skipped}
    set asked 1
    if {![catch {$w engine} engine] && [string match "* codecs" $engine]} {return installed}
    set answer [tk_messageBox -parent [winfo toplevel $w] -type yesno -icon question \
        -title "Video codecs" -message "This page plays video in a format that needs the codecs H.264 and AAC." \
        -detail "Download the Chromium engine with these codecs? The app uses it from its next start. ($type)"]
    if {$answer ne "yes"} {return asked}
    set t .__ztk_codecs
    destroy $t
    toplevel $t
    wm title $t "Video codecs"
    ttk::label $t.l -text "Downloading the Chromium engine with the codecs..."
    ttk::progressbar $t.p -mode indeterminate -length 280
    pack $t.l $t.p -padx 16 -pady 8
    $t.p start
    if {[catch {ztk::get chromium-codecs -command [list ::ztk::priv::codecs::done $t]} msg]} {
        after idle [list ::ztk::priv::codecs::done $t error $msg]
    }
    return asked
}

proc ::ztk::priv::codecs::done {t how text} {
    destroy $t
    if {$how eq "ok"} {
        tk_messageBox -type ok -icon info -title "Video codecs" -message "The codecs are installed." -detail "Start the app again to play this video."
    } else {
        tk_messageBox -type ok -icon error -title "Video codecs" -message "The download failed." -detail $text
    }
}
