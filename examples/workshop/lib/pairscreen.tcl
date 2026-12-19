# The first run on a board with no network: the setup with a phone. The
# board makes its own Wi-Fi network (tclos::wifi ap), and the screen
# shows a QR code that joins it. Once a phone is on it, a second code
# opens the page of pair.tcl, where the phone types the home Wi-Fi, its
# password, and the key. Then the board leaves its network and joins the
# home one.
#
# The contract of the board: `tclos::wifi ap start SSID PASSWORD` starts
# the network and gives the address of the board on it, `tclos::wifi ap
# status` gives a dict with `clients` (the count of phones on it), and
# `tclos::wifi ap stop` ends it. Without them, or without a random
# source, `available` is 0 and the setup asks on the screen.
#
# The screen is one canvas: the steps on the left, the code on a light
# card on the right (a camera needs dark on light), each size scaled by
# the short side of the window over 1080. A narrow window puts the code
# above the steps. A tap on the card moves to the next step, for a phone
# whose join the board does not see.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::pairscreen {
    variable step 1
    variable sec {}
    variable addr ""
    # The port of the page; a test sets another before it loads.
    variable port
    if {![info exists port]} { set port 80 }
    variable got {}
    variable poll ""
    # setup: the network of the board; home: the home Wi-Fi.
    variable mode setup
    # Called with no argument once the board is online and the key is
    # set, or with the word "screen" to ask on the screen instead.
    variable finish ""
}

proc ::workshop::pairscreen::available {} {
    if {[info commands ::tclos::wifi] eq ""} { return 0 }
    if {[catch {::tclos::wifi ap status}]} { return 0 }
    if {[catch {::workshop::pair::secrets}]} { return 0 }
    return 1
}

# Builds the screen in the frame F.
proc ::workshop::pairscreen::build {f} {
    ttk::frame $f
    canvas $f.c -bg #0c0b0a -highlightthickness 0
    pack $f.c -fill both -expand 1
    bind $f.c <Configure> ::workshop::pairscreen::draw
    $f.c bind card <ButtonRelease-1> ::workshop::pairscreen::next
}

# Starts the network and the page, and shows step 1.
proc ::workshop::pairscreen::start {f done} {
    variable sec; variable addr; variable step; variable got; variable finish; variable port
    variable frame $f
    variable mode setup
    set finish $done
    set got {}
    set sec [::workshop::pair::secrets]
    if {[catch {::tclos::wifi ap start [dict get $sec ssid] [dict get $sec password]} addr]} {
        {*}$finish screen
        return
    }
    if {[catch {::workshop::pair::start $port [dict get $sec code] [list \
            {ssid {Your home Wi-Fi name} text} \
            {wifi {Its password} secret} \
            {key {The key of the API} secret}] ::workshop::pairscreen::took} err]} {
        catch {::tclos::wifi ap stop}
        {*}$finish screen
        return
    }
    set step 1
    draw
    watch
}

# After the setup: the board is on the home Wi-Fi, and a phone on the
# same network types the key on the page. No network of the board.
# DONE gets no argument after the key, and "screen" when the page closed
# or the board has no address.
proc ::workshop::pairscreen::startHome {f done} {
    variable sec; variable addr; variable step; variable got; variable finish; variable port
    variable frame $f
    variable mode home
    variable note ""
    set finish $done
    set got {}
    set sec [::workshop::pair::secrets]
    if {[catch {::tclos::wifi status} st] || [dict get $st state] ne "up" || ![dict exists $st ip] || [dict get $st ip] eq ""} {
        {*}$finish screen
        return
    }
    set addr [dict get $st ip]
    if {[catch {::workshop::pair::start $port [dict get $sec code] \
            {{key {The key of the API} secret}} ::workshop::pairscreen::took}]} {
        {*}$finish screen
        return
    }
    set step 2
    draw
    watch
}

# Each second until the join: step 2 once a phone is on the network of
# the board, and the end of the network when the page closed by itself
# (10 minutes with no request): then the setup asks on the screen.
proc ::workshop::pairscreen::watch {} {
    variable step; variable poll; variable finish
    # A new start while a poll waits: one poll only.
    if {$poll ne ""} { after cancel $poll; set poll "" }
    if {$step >= 4} return
    variable mode
    if {$::workshop::pair::server eq ""} {
        if {$mode eq "setup"} { catch {::tclos::wifi ap stop} }
        {*}$finish screen
        return
    }
    if {$step == 1 && ![catch {::tclos::wifi ap status} st] && [dict exists $st clients] && [dict get $st clients] > 0} {
        next
    }
    set poll [after 1000 ::workshop::pairscreen::watch]
}

proc ::workshop::pairscreen::next {} {
    variable step
    if {$step == 1} { set step 2; draw }
}

# A field of the page: the values stay in memory until the join.
proc ::workshop::pairscreen::took {what args} {
    variable got; variable step
    if {$what eq "field"} {
        lassign $args name value
        if {$name eq "key"} {
            set value [string trim $value]
            if {$value ne ""} { ::workshop::store::setSettings key $value }
        } else {
            dict set got $name $value
        }
        if {$step < 3} { set step 3; draw }
        return
    }
    # done: the board leaves its network and joins the home one.
    variable mode; variable finish; variable poll
    if {$mode eq "home"} {
        ::workshop::pair::stop
        if {$poll ne ""} { after cancel $poll; set poll "" }
        set got {}
        set step 4
        after 300 $finish
        return
    }
    after 300 ::workshop::pairscreen::join
}

proc ::workshop::pairscreen::join {} {
    variable got; variable poll; variable step
    set step 4
    ::workshop::pair::stop
    if {$poll ne ""} { after cancel $poll }
    catch {::tclos::wifi ap stop}
    set ssid [expr {[dict exists $got ssid] ? [string trim [dict get $got ssid]] : ""}]
    set pw [expr {[dict exists $got wifi] ? [dict get $got wifi] : ""}]
    # The password goes to the board and is kept nowhere here.
    set got {}
    set step 4
    draw
    if {$ssid eq "" || [catch {::tclos::wifi join $ssid $pw}]} {
        failed "the name of the Wi-Fi was empty"
        return
    }
    after 500 ::workshop::pairscreen::joining
}

proc ::workshop::pairscreen::joining {} {
    variable finish
    if {[catch {::tclos::wifi status} st]} { set st {state failed why "no status"} }
    switch -- [dict get $st state] {
        up { {*}$finish }
        failed { failed [expr {[dict exists $st why] ? [dict get $st why] : ""}] }
        default { after 500 ::workshop::pairscreen::joining }
    }
}

# The join failed: a new network and new codes, from step 1.
proc ::workshop::pairscreen::failed {why} {
    variable frame; variable finish
    variable note "That didn't work[expr {$why ne "" ? ": $why" : ""}]. Scan the code again, and check the password."
    start $frame $finish
}

proc ::workshop::pairscreen::stop {} {
    variable poll; variable mode
    ::workshop::pair::stop
    if {$poll ne ""} { after cancel $poll; set poll "" }
    if {$mode eq "setup"} { catch {::tclos::wifi ap stop} }
}

# A font of SIZE points at the scale U.
proc ::workshop::pairscreen::F {u size {bold ""}} { list TkDefaultFont [expr {max(9, round($size * $u))}] {*}$bold }

proc ::workshop::pairscreen::draw {} {
    variable frame; variable step; variable sec; variable addr; variable port; variable note; variable mode
    if {![info exists frame] || ![winfo exists $frame.c]} return
    set c $frame.c
    $c delete all
    set w [winfo width $c]
    set h [winfo height $c]
    if {$w < 50 || $sec eq ""} return
    set u [expr {min($w, $h) / 1080.0}]
    set home [expr {$mode eq "home"}]
    set wide [expr {$w >= $h * 1.2}]
    # The code of the step.
    set text [expr {$step == 1 ? [::workshop::qr::wifi [dict get $sec ssid] [dict get $sec password]] \
        : "http://$addr[expr {$port == 80 ? "" : ":$port"}]/?code=[dict get $sec code]"}]
    set rows [::workshop::qr::matrix $text]
    set mods [expr {[llength $rows] + 8}]
    set box [expr {$wide ? min($h * 0.56, $w * 0.34) : min($w * 0.7, $h * 0.42)}]
    set unit [expr {max(2, int($box / $mods))}]
    set side [expr {$unit * $mods}]
    set pad [expr {28 * $u}]
    if {$wide} {
        set qx [expr {round($w * 0.73 - $side / 2.0)}]
        set qy [expr {round($h * 0.46 - $side / 2.0)}]
        set lx [expr {104 * $u}]
        set ty [expr {$h * 0.28}]
        set tw [expr {$qx - $pad - $lx - 48 * $u}]
    } else {
        set qx [expr {($w - $side) / 2}]
        set qy [expr {round(48 * $u + $pad)}]
        set lx [expr {40 * $u}]
        set ty [expr {$qy + $side + $pad + 90 * $u}]
        set tw [expr {$w - 2 * $lx}]
    }
    $c create rectangle [expr {$qx - $pad}] [expr {$qy - $pad}] [expr {$qx + $side + $pad}] [expr {$qy + $side + $pad}] -fill #f4efe6 -outline "" -tags card
    ::workshop::qr::draw $c $qx $qy $unit $text #0c0b0a #f4efe6 card
    set cap [switch $step {
        1 {format "Network  %s" [dict get $sec ssid]}
        2 {string cat "Waiting for your phone…"}
        3 {string cat "Your phone is typing…"}
        default {expr {$home ? "Saved." : "Joining your Wi-Fi…"}}
    }]
    $c create text [expr {$qx + $side / 2.0}] [expr {$qy + $side + $pad + 40 * $u}] -text $cap -fill #8f8a80 -font [F $u 18]
    # The title and the steps.
    $c create text $lx $ty -anchor w -text [expr {$home ? "Type on your phone" : "Set up with your phone"}] -fill #f4efe6 -font [F $u 44 bold]
    set sub [expr {[info exists note] && $note ne "" ? $note : "Your phone's keyboard is easier than this screen. Nothing you type is shown here."}]
    $c create text $lx [expr {$ty + 50 * $u}] -anchor nw -width $tw -fill [expr {[info exists note] && $note ne "" ? "#ff9a5a" : "#a8a197"}] -font [F $u 20] -text $sub
    set y [expr {$ty + 200 * $u}]
    set n 1
    set steps [expr {$home ? {
        {Open the page} {Scan with a phone on the same Wi-Fi.}
        {Type on your phone} {Your key goes to this board only.}
    } : {
        {Join the setup Wi-Fi} {Point your camera at the code, and tap Join.}
        {Open the setup page} {Scan the new code. It works for this phone only.}
        {Type on your phone} {Your home Wi-Fi and its password, then your key.}
    }}]
    foreach {title sub} $steps {
        set k [expr {$home ? $n + 1 : $n}]
        set on [expr {$k == $step}]
        set done [expr {$k < $step}]
        set col [expr {$on ? "#ff9a5a" : ($done ? "#6f9a6a" : "#4a4640")}]
        set r [expr {26 * $u}]
        $c create oval $lx [expr {$y - $r}] [expr {$lx + 2 * $r}] [expr {$y + $r}] -fill [expr {$on ? "#ff9a5a" : "#0c0b0a"}] -outline $col -width [expr {max(1, 3 * $u)}]
        $c create text [expr {$lx + $r}] $y -text [expr {$done ? "✓" : $n}] -fill [expr {$on ? "#0c0b0a" : $col}] -font [F $u 20 bold]
        $c create text [expr {$lx + 86 * $u}] [expr {$y - 14 * $u}] -anchor w -text $title -fill [expr {$on ? "#f4efe6" : "#8f8a80"}] -font [F $u 24 bold]
        $c create text [expr {$lx + 86 * $u}] [expr {$y + 22 * $u}] -anchor w -text $sub -fill [expr {$on ? "#c9c3b8" : "#5f5a53"}] -font [F $u 18]
        set y [expr {$y + 130 * $u}]
        incr n
    }
    $c create text [expr {$w - 104 * $u}] [expr {$h - 60 * $u}] -anchor e -text [expr {$home ? "The page closes by itself in 10 minutes." : "The setup network closes by itself in 10 minutes."}] -fill #4a4640 -font [F $u 15]
}
