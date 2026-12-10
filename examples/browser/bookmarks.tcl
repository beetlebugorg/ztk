# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The bookmarks bar: a button for each bookmark and a menu button for
#! each folder, left to right, and a » button at the right end with a
#! menu of the ones that do not fit.
#!
#! An item of `list` is {URL TITLE} for a bookmark, or {folder NAME ITEMS}
#! for a folder of bookmarks. A click opens a bookmark, a middle click or
#! a click with the modifier of the platform opens it in a new tab, and
#! the right button gives a menu: open, open in a new tab, edit, and
#! delete. `save` writes the list to a file, and `load` reads it back,
#! so the bookmarks stay from one run to the next.
#!
#! At each change of the width of the bar, `layout` packs the buttons
#! that fit in the room left of the » button and puts the others in its
#! menu, so a narrow window loses bookmarks from the right first. The
#! widths are the requested widths of the buttons: they do not change
#! with the room, so the count is exact.

namespace eval bookmarks {
    variable bar ""
    variable list {}       ;# the items: {url title} or {folder name items}
    variable onopen {}     ;# command prefix: open an address
    variable onnew {}      ;# command prefix: open an address in a new tab
    variable file ""       ;# the file of the list, or "" for none
    variable fits -1       ;# the number of buttons that showed last
    variable nsub 0        ;# the count of the menus of the folders
}

proc bookmarks::init {bar onopen {onnew {}}} {
    set ::bookmarks::bar $bar
    set ::bookmarks::onopen $onopen
    set ::bookmarks::onnew [expr {$onnew eq "" ? $onopen : $onnew}]
    ztk::class $bar add bookmarks
    menubutton $bar.more -image [icons::of more] -menu $bar.more.m -takefocus 0
    ztk::class $bar.more add flat more
    ztk::tooltip $bar.more "More bookmarks"
    menu $bar.more.m -tearoff 0
    menu $bar.ctx -tearoff 0
    bind $bar <Configure> bookmarks::layout
}

proc bookmarks::isFolder {item} {
    expr {[llength $item] == 3 && [lindex $item 0] eq "folder"}
}

# Each bookmark of the list and of its folders: {url title}.
proc bookmarks::flat {{items -}} {
    if {$items eq "-"} { set items $::bookmarks::list }
    set out {}
    foreach item $items {
        if {[isFolder $item]} { lappend out {*}[flat [lindex $item 2]] } else { lappend out $item }
    }
    return $out
}

proc bookmarks::add {url title} {
    lappend ::bookmarks::list [list $url $title]
    changed
}

proc bookmarks::addFolder {name items} {
    lappend ::bookmarks::list [list folder $name $items]
    changed
}

proc bookmarks::has {url} {
    expr {[lsearch -index 0 -exact [flat] $url] >= 0}
}

# Removes each bookmark of the address `url`, also in the folders.
proc bookmarks::remove {url} {
    variable list
    set list [removeFrom $list $url]
    changed
}
proc bookmarks::removeFrom {items url} {
    set out {}
    foreach item $items {
        if {[isFolder $item]} {
            lappend out [list folder [lindex $item 1] [removeFrom [lindex $item 2] $url]]
        } elseif {[lindex $item 0] ne $url} {
            lappend out $item
        }
    }
    return $out
}

# Changes the address and the title of the bookmark of `url`.
proc bookmarks::edit {url newurl title} {
    variable list
    set list [editIn $list $url $newurl $title]
    changed
}
proc bookmarks::editIn {items url newurl title} {
    lmap item $items {
        if {[isFolder $item]} {
            list folder [lindex $item 1] [editIn [lindex $item 2] $url $newurl $title]
        } elseif {[lindex $item 0] eq $url} {
            list $newurl $title
        } else {
            set item
        }
    }
}

# ---- the file ----

# Reads the list from `file`, and saves each change there. Gives 1 when
# the file exists.
proc bookmarks::load {file} {
    set ::bookmarks::file $file
    if {![file exists $file]} { return 0 }
    set f [open $file]
    set text [read $f]
    close $f
    if {[catch {llength $text}]} { return 0 }
    set ::bookmarks::list $text
    changed 0
    return 1
}

proc bookmarks::save {} {
    variable file
    if {$file eq ""} return
    catch {
        file mkdir [file dirname $file]
        set f [open $file w]
        puts $f $::bookmarks::list
        close $f
    }
}

# ---- the buttons ----

proc bookmarks::changed {{store 1}} {
    variable bar
    if {$store} { save }
    if {$bar eq "" || ![winfo exists $bar]} return
    foreach w [winfo children $bar] {
        if {[regexp {\.b[0-9]+$} $w]} { destroy $w }
    }
    set i 0
    foreach item $::bookmarks::list {
        set w $bar.b$i
        if {[isFolder $item]} {
            menubutton $w -text [lindex $item 1] -menu $w.m -takefocus 0
            menu $w.m -tearoff 0
            fillMenu $w.m [lindex $item 2]
            ztk::class $w add flat bookmark folder
        } else {
            lassign $item url title
            button $w -text $title -takefocus 0 -command [list {*}$::bookmarks::onopen $url]
            ztk::class $w add flat bookmark
            ztk::tooltip $w $url
            bind $w <ButtonRelease-2> [list {*}$::bookmarks::onnew $url]
            bind $w <[app::mod]-ButtonRelease-1> "[list {*}$::bookmarks::onnew $url]; break"
            bind $w <ButtonPress-3> [list bookmarks::context %X %Y $url $title]
        }
        incr i
    }
    variable fits -1
    layout
}

proc bookmarks::fillMenu {m items} {
    foreach item $items {
        if {[isFolder $item]} {
            set sub $m.f[incr ::bookmarks::nsub]
            menu $sub -tearoff 0
            fillMenu $sub [lindex $item 2]
            $m add cascade -label [lindex $item 1] -menu $sub
        } else {
            lassign $item url title
            $m add command -label $title -command [list {*}$::bookmarks::onopen $url]
        }
    }
}

# The menu of the right button on a bookmark.
proc bookmarks::context {X Y url title} {
    set m $::bookmarks::bar.ctx
    $m delete 0 end
    $m add command -label "Open" -command [list {*}$::bookmarks::onopen $url]
    $m add command -label "Open in new tab" -command [list {*}$::bookmarks::onnew $url]
    $m add separator
    $m add command -label "Edit…" -command [list bookmarks::editDialog $url $title]
    $m add command -label "Delete" -command [list bookmarks::remove $url]
    tk_popup $m $X $Y
}

# A small window to change the name and the address of a bookmark.
proc bookmarks::editDialog {url title} {
    set d .bmedit
    destroy $d
    toplevel $d
    wm title $d "Edit bookmark"
    wm transient $d .
    set ::bookmarks::ename $title
    set ::bookmarks::eurl $url
    ttk::frame $d.f -padding 16
    ttk::label $d.f.ln -text Name
    ttk::entry $d.f.n -textvariable ::bookmarks::ename -width 40
    ttk::label $d.f.lu -text Address
    ttk::entry $d.f.u -textvariable ::bookmarks::eurl -width 40
    ttk::frame $d.f.b
    ttk::button $d.f.b.cancel -text Cancel -command [list destroy $d]
    ttk::button $d.f.b.ok -text Save -default active -command [list bookmarks::editDone $d $url]
    grid $d.f.ln $d.f.n -sticky w -pady 4
    grid $d.f.lu $d.f.u -sticky w -pady 4
    grid configure $d.f.ln $d.f.lu -padx {0 12}
    grid $d.f.b - -sticky e -pady {12 0}
    pack $d.f.b.cancel $d.f.b.ok -side left -padx {8 0}
    pack $d.f -fill both -expand 1
    bind $d <Return> [list bookmarks::editDone $d $url]
    bind $d <Escape> [list destroy $d]
    focus $d.f.n
    $d.f.n selection range 0 end
}

proc bookmarks::editDone {d url} {
    set u [string trim $::bookmarks::eurl]
    set n [string trim $::bookmarks::ename]
    if {$u ne "" && $n ne ""} { edit $url $u $n }
    destroy $d
}

proc bookmarks::layout {} {
    variable bar
    variable list
    variable fits
    if {$bar eq "" || ![winfo exists $bar]} return
    set room [expr {[winfo width $bar] - [winfo reqwidth $bar.more] - 12}]
    set n 0
    set x 0
    foreach item $list {
        if {![winfo exists $bar.b$n]} break
        incr x [expr {[winfo reqwidth $bar.b$n] + 2}]
        if {$x > $room} break
        incr n
    }
    if {$n == $fits} return
    set fits $n
    foreach i [lseq [llength $list]] {
        if {![winfo exists $bar.b$i]} continue
        if {$i < $n} { pack $bar.b$i -side left -padx {0 2} } else { pack forget $bar.b$i }
    }
    # The » button and its menu: the items from the first that does not
    # fit.
    $bar.more.m delete 0 end
    foreach c [winfo children $bar.more.m] { destroy $c }
    fillMenu $bar.more.m [lrange $list $n end]
    if {$n < [llength $list]} {
        pack $bar.more -side right
    } else {
        pack forget $bar.more
    }
}
