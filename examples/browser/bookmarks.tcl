# SPDX-License-Identifier: BSD-2-Clause
#! The bookmarks bar: a button for each bookmark, left to right, and a »
#! button at the right end with a menu of the ones that do not fit.
#!
#! At each change of the width of the bar, `layout` packs the buttons
#! that fit in the room left of the » button and puts the others in its
#! menu, so a narrow window loses bookmarks from the right first. The
#! widths are the requested widths of the buttons: they do not change
#! with the room, so the count is exact.

namespace eval bookmarks {
    variable bar ""
    variable list {}       ;# {url title} of each bookmark
    variable onopen {}     ;# command prefix: open an address
    variable fits -1       ;# the number of buttons that showed last
}

proc bookmarks::init {bar onopen} {
    set ::bookmarks::bar $bar
    set ::bookmarks::onopen $onopen
    ztk::class $bar add bookmarks
    menubutton $bar.more -image [icons::of more] -menu $bar.more.m -takefocus 0
    ztk::class $bar.more add flat more
    ztk::tooltip $bar.more "More bookmarks"
    menu $bar.more.m -tearoff 0
    bind $bar <Configure> bookmarks::layout
}

proc bookmarks::add {url title} {
    variable bar
    variable list
    set i [llength $list]
    lappend list [list $url $title]
    button $bar.b$i -text $title -takefocus 0 -command [list {*}$::bookmarks::onopen $url]
    ztk::class $bar.b$i add flat bookmark
    ztk::tooltip $bar.b$i $url
    variable fits -1
    layout
}

proc bookmarks::has {url} {
    variable list
    expr {[lsearch -index 0 -exact $list $url] >= 0}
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
        incr x [expr {[winfo reqwidth $bar.b$n] + 2}]
        if {$x > $room} break
        incr n
    }
    if {$n == $fits} return
    set fits $n
    foreach i [lseq [llength $list]] {
        if {$i < $n} { pack $bar.b$i -side left -padx {0 2} } else { pack forget $bar.b$i }
    }
    # The » button and its menu: the bookmarks from the first that does
    # not fit.
    $bar.more.m delete 0 end
    foreach item [lrange $list $n end] {
        lassign $item url title
        $bar.more.m add command -label $title -command [list {*}$::bookmarks::onopen $url]
    }
    if {$n < [llength $list]} {
        pack $bar.more -side right
    } else {
        pack forget $bar.more
    }
}
