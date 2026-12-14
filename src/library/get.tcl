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

# The offers of a package of the Chromium engine (ztk#1900, ztk#1871),
# for the bindings of an app:
#   bind .w <<WebviewCodecs>> {ztk::webview::offerCodecs %W %d}
#   ztk::webview::offerEngine .w
# Each one asks once for each run of the app, downloads the package with
# a progress window, and says that the next start uses it. Each returns
# asked, skipped, or installed. With CI set, no dialog shows.
namespace eval ::ztk::webview {}
# spec has the word of ztk::get for each package: a test with a mirror of
# one release (ZTK_PACKAGE_URL) gives it a version, such as chromium@1.1.0.
namespace eval ::ztk::priv::codecs {
    variable asked {}
    variable spec
    array set spec {chromium chromium chromium-codecs chromium-codecs}
}

proc ::ztk::webview::offerCodecs {w type} {
    if {![catch {$w engine} engine] && [string match "* codecs" $engine]} {return installed}
    ::ztk::priv::codecs::offer chromium-codecs [winfo toplevel $w] "Video codecs" \
        "This page plays video in a format that needs the codecs H.264 and AAC." \
        "Download the Chromium engine with these codecs? The app uses it from its next start. ($type)" \
        "Start the app again to play this video."
}

proc ::ztk::webview::offerEngine {w args} {
    set ask 1
    foreach {k v} $args {
        if {$k ne "-ask" || [llength $args] != 2} {
            return -code error -errorcode {TCL WRONGARGS} "wrong # args: should be \"ztk::webview::offerEngine w ?-ask boolean?\""
        }
        set ask [expr {!!$v}]
    }
    if {[catch {$w engine -reason} reason] || ![string match "*not installed*" $reason]} {return installed}
    ::ztk::priv::codecs::offer chromium [winfo toplevel $w] "Chromium engine" \
        "This app shows its pages with the Chromium engine. This computer does not have it." \
        "Download it? It is about 120 MB. The app uses it from its next start, and until then it uses the web view of the system." \
        "Start the app again to use the Chromium engine." $ask
}

proc ::ztk::priv::codecs::offer {pkg parent title message detail after {ask 1}} {
    variable asked
    if {$pkg in $asked || [::ztk::priv::get_ci]} {return skipped}
    lappend asked $pkg
    if {$ask} {
        set answer [tk_messageBox -parent $parent -type yesno -icon question -title $title -message $message -detail $detail]
        if {$answer ne "yes"} {return asked}
    }
    set t .__ztk_codecs
    destroy $t
    toplevel $t
    wm title $t $title
    ttk::label $t.l -text "Downloading the $title..."
    ttk::progressbar $t.p -mode indeterminate -length 280
    pack $t.l $t.p -padx 16 -pady 8
    $t.p start
    set done [list ::ztk::priv::codecs::done $t $title $after]
    variable spec
    if {[catch {ztk::get $spec($pkg) -command $done} msg]} {
        after idle [list {*}$done error $msg]
    }
    return asked
}

proc ::ztk::priv::codecs::done {t title after how text} {
    destroy $t
    if {$how eq "ok"} {
        tk_messageBox -type ok -icon info -title $title -message "The download is complete." -detail $after
    } else {
        tk_messageBox -type ok -icon error -title $title -message "The download failed." -detail $text
    }
}
