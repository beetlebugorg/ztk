# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The address bar: a field for an address or a search, and a list of
#! suggestions under it as the user types.
#!
#! The list is a frame that `place` puts over the window, under the
#! field and as wide as it, so it needs no second window and works the
#! same on each platform and in the browser. Its rows come from
#! `data::suggest`: a search for the text first, then the history and the
#! sites that match. Up and Down move the highlight, Return opens the
#! highlighted row or the text, and Escape or a click elsewhere closes the
#! list and puts back the address of the page.

namespace eval address {
    variable w ""          ;# the frame of the bar
    variable text ""       ;# the text of the field
    variable rows {}       ;# the suggestions that show: {kind url title}
    variable hi -1         ;# the highlighted row, or -1
    variable shown ""      ;# the address of the page in the current tab
    variable onopen {}     ;# command prefix: open an address
}

proc address::init {w onopen} {
    set ::address::w $w
    set ::address::onopen $onopen
    frame $w
    ztk::class $w add address
    ttk::entry $w.e -textvariable ::address::text -placeholder "Search or type an address"
    pack $w.e -fill x -expand 1
    bind $w.e <KeyRelease> {address::typed %K}
    bind $w.e <Down> {address::move 1; break}
    bind $w.e <Up> {address::move -1; break}
    bind $w.e <Return> {address::go; break}
    bind $w.e <KP_Enter> {address::go; break}
    bind $w.e <Escape> {address::cancel; break}
    bind $w.e <FocusIn> {$::address::w.e selection range 0 end}
    bind $w.e <FocusOut> {after idle address::hideIfAway}
    frame .suggest
    ztk::class .suggest add suggest
}

# Shows the address of the page, unless the user is typing.
proc address::show {url} {
    variable w
    variable shown
    variable text
    set shown [expr {$url eq "start" ? "" : $url}]
    if {[focus] ne "$w.e"} { set text $shown }
}

proc address::focus {} {
    variable w
    ::focus $w.e
    $w.e selection range 0 end
    $w.e icursor end
}

# ---- the suggestions ----

proc address::typed {key} {
    if {$key in {Up Down Return KP_Enter Escape Tab Shift_L Shift_R Control_L Control_R Meta_L Meta_R Alt_L Alt_R Left Right}} return
    variable rows [data::suggest $::address::text]
    variable hi [expr {[llength $rows] ? 0 : -1}]
    fill
}

# Makes a row for each suggestion and places the list under the field.
proc address::fill {} {
    variable w
    variable rows
    variable hi
    foreach c [winfo children .suggest] { destroy $c }
    if {$rows eq ""} { place forget .suggest; return }
    set i 0
    foreach row $rows {
        lassign $row kind url title
        set r .suggest.r$i
        frame $r
        ztk::class $r add suggestion
        if {$i == $hi} { ztk::class $r add hi }
        label $r.kind -image [icons::of [dict get {search search history history site page} $kind]]
        label $r.title -text $title -anchor w
        ztk::class $r.kind add kind
        pack $r.kind -side left
        pack $r.title -side left
        if {$kind ne "search"} {
            label $r.url -text $url -anchor w
            ztk::class $r.url add url
            pack $r.url -side left -padx 8
        }
        foreach part [concat [winfo children $r] [list $r]] {
            bind $part <Enter> [list address::highlight $i]
            bind $part <ButtonRelease-1> [list address::pick $i]
        }
        pack $r -fill x
        incr i
    }
    place .suggest -in $w -x 0 -rely 1 -y 4 -relwidth 1
    raise .suggest
}

proc address::highlight {i} {
    variable hi
    if {$hi >= 0 && [winfo exists .suggest.r$hi]} { ztk::class .suggest.r$hi remove hi }
    set hi $i
    if {$i >= 0} { ztk::class .suggest.r$i add hi }
}

proc address::move {d} {
    variable rows
    variable hi
    if {$rows eq ""} { typed "" ; return }
    highlight [expr {($hi + $d + [llength $rows]) % [llength $rows]}]
}

# Opens the highlighted row, or the text when no row is highlighted.
proc address::go {} {
    variable rows
    variable hi
    if {$hi >= 0} { pick $hi; return }
    open [data::resolve $::address::text]
}

proc address::pick {i} {
    variable rows
    open [lindex $rows $i 1]
}

proc address::open {url} {
    variable w
    hide
    ::focus [winfo toplevel $w]
    {*}$::address::onopen $url
}

proc address::hide {} {
    variable rows {}
    variable hi -1
    place forget .suggest
}

proc address::cancel {} {
    variable text $::address::shown
    hide
}

# The field lost the focus: close the list unless the focus is in it.
proc address::hideIfAway {} {
    variable w
    set f [::focus]
    if {$f eq "$w.e" || [string match .suggest* $f]} return
    hide
    set ::address::text $::address::shown
}
