# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The Network panel: a list of the requests of the page of the current
#! tab, with the status, the type, the size, and the time of each one.
#! It needs the Chromium engine (`-engine chromium`), whose web views
#! give `<<WebviewRequest>>` after `traffic on`. The panel shows below
#! the page; Ctrl+Alt+I (Cmd+Alt+I on macOS) opens and closes it.
#!
#! Each tab keeps its own requests, and a new page of the tab (a request
#! of the type `mainframe`) starts a new list. The views send their
#! requests only while the panel is open.

namespace eval network {
    variable panel ""  ;# the frame of the panel
    variable tree ""   ;# its treeview
    variable on 0      ;# 1: the panel shows
    variable current "" ;# the tab that the list shows
    variable rows      ;# per tab: the dict of each request, in order
    variable views     ;# per tab: its web view
    array set rows {}
    array set views {}
}

# Makes the panel in the frame `panel`, which the caller packs.
proc network::init {panel} {
    variable tree
    set ::network::panel $panel
    frame $panel -borderwidth 0
    frame $panel.head
    label $panel.head.title -text Network
    button $panel.head.clear -text Clear -command network::clear
    pack $panel.head.title -side left -padx 8
    pack $panel.head.clear -side right -padx 4 -pady 2
    pack $panel.head -side top -fill x
    set tree $panel.list
    ttk::treeview $tree -columns {status type size time} -height 8 \
        -yscrollcommand [list $panel.sb set]
    ttk::scrollbar $panel.sb -command [list $tree yview]
    foreach {col text width anchor} {#0 Name 320 w status Status 70 e type Type 100 w size Size 80 e time Time 80 e} {
        $tree heading $col -text $text -anchor $anchor
        $tree column $col -width $width -anchor $anchor -stretch [expr {$col eq "#0"}]
    }
    pack $panel.sb -side right -fill y
    pack $tree -side left -fill both -expand 1
}

# The web view `w` of the tab `id`: its requests go to the panel.
proc network::watch {id w} {
    variable views
    set views($id) $w
    set ::network::rows($id) {}
    bind $w <<WebviewRequest>> [list network::add $id %d]
    if {$::network::on} { catch {$w traffic on} }
}

proc network::forget {id} {
    unset -nocomplain ::network::rows($id) ::network::views($id)
}

# A request of the tab `id` ended: its dict `r` goes to the list.
proc network::add {id r} {
    variable rows
    if {[dict get $r type] eq "mainframe"} { set rows($id) {} ; if {$id eq $::network::current} { fill } }
    lappend rows($id) $r
    if {$id eq $::network::current && $::network::on} { insert $r }
}

# The values of the row of a request.
proc network::values {r} {
    set status [expr {[dict get $r error] ne "" ? [dict get $r error] : [dict get $r status]}]
    set bytes [dict get $r bytes]
    set size [expr {$bytes < 1024 ? "$bytes B" : [format "%.1f kB" [expr {$bytes / 1024.0}]]}]
    set ms [expr {round([dict get $r end] - [dict get $r start])}]
    list $status [dict get $r type] $size "$ms ms"
}

# The name of a request: the last part of its path, or its host.
proc network::name {url} {
    set path [lindex [split [regsub {[?#].*} $url ""] /] end]
    if {$path eq ""} { set path [lindex [split $url /] 2] }
    return $path
}

proc network::insert {r} {
    variable tree
    $tree insert {} end -text [name [dict get $r url]] -values [values $r]
    $tree see [lindex [$tree children {}] end]
}

# Fills the list with the requests of the current tab.
proc network::fill {} {
    variable tree
    $tree delete [$tree children {}]
    if {![info exists ::network::rows($::network::current)]} return
    foreach r $::network::rows($::network::current) { insert $r }
}

# The tab `id` shows.
proc network::show {id} {
    set ::network::current $id
    if {$::network::on} { fill }
}

proc network::clear {} {
    set ::network::rows($::network::current) {}
    fill
}

# Opens or closes the panel below the widget `below`.
proc network::toggle {below} {
    variable on
    variable panel
    set on [expr {!$on}]
    foreach id [array names ::network::views] {
        catch {$::network::views($id) traffic $on}
    }
    if {$on} {
        pack $panel -side bottom -fill x -before $below
        fill
    } else {
        pack forget $panel
    }
}
