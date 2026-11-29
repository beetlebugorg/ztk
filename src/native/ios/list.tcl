# ztk::ios: the list screen.
# SPDX-License-Identifier: BSD-2-Clause
#
# A list screen is a table of rows in sections, as the lists of Settings
# and Mail. Its data source is a set of methods that a subclass
# overrides: sections, rows, title, cell, select, and for the swipe
# actions of a row, actions and swiped. UIKit asks only for
# the rows on the screen, and src/native/command.zig runs each question
# at once through ztk::ios::_query. The method cell gets one cell object,
# the same for each row: it changes the row that UIKit asks for, and it
# needs each option of the row, as UIKit reuses the rows that scroll out.
#
# -style is set by new only: UIKit makes a table with its style.

# Runs a question of a view: src/native/command.zig calls it.
proc ztk::ios::_query {handle what args} {
    variable objects
    if {![info exists objects($handle)]} { return "" }
    $objects($handle) _query $what {*}$args
}

oo::class create ztk::ios::ListScreen {
    superclass ztk::ios::Object
    mixin ztk::ios::Navigable
    variable Style Cell
    constructor {args} {
        set Style insetGrouped
        set rest {}
        if {[llength $args] % 2 == 0} {
            foreach {opt value} $args {
                if {$opt eq "-style"} { set Style $value } else { lappend rest $opt $value }
            }
        } else {
            set rest $args
        }
        next list {-title {} -style insetGrouped} {-title} {*}$rest
        set Cell [ztk::ios::Cell new [self]]
    }
    destructor {
        if {[info exists Cell] && [info object isa object $Cell]} { $Cell destroy }
        next
    }
    method _newArgs {} { return [list $Style] }
    method configure {args} {
        if {[llength $args] >= 2 && [llength $args] % 2 == 0 && [dict exists $args -style]} {
            return -code error -errorcode {ZTK IOS READONLY -style} "-style of a list is set by new only"
        }
        next {*}$args
    }
    method cget {opt} {
        if {$opt eq "-style"} { return $Style }
        next $opt
    }

    # The data source. A subclass overrides these methods.

    # The number of sections.
    method sections {} { return 1 }
    # The number of rows of a section.
    method rows {section} { return 0 }
    # The title over a section, or an empty string for none.
    method title {section} { return "" }
    # Fills the row: `$cell configure -text ...`.
    method cell {section row cell} {}
    # Runs at a tap on a row.
    method select {section row} {}
    # The swipe actions of a row: a list of {LABEL ?STYLE?}, with the
    # style normal or destructive. The first action is at the right edge.
    method actions {section row} { return {} }
    # Runs at a tap on a swipe action, with its label.
    method swiped {section row label} {}
    # Runs when the screen leaves its navigation stack, before destroy.
    method closed {} {}

    # reload: asks the data source again for each row on the screen.
    method reload {} {
        ztk::ios::_view reload [my _handle]
        return
    }
    # invoke SECTION ROW: runs select as a tap on the row does (for tests).
    method invoke {section row} {
        ztk::ios::_view select [my _handle] $section $row
        return
    }
    # invokeAction SECTION ROW INDEX: runs swiped as a tap on the swipe
    # action INDEX does (for tests).
    method invokeAction {section row index} {
        ztk::ios::_view swipe [my _handle] $section $row $index
        return
    }
    method _query {what args} {
        switch -- $what {
            actions {
                set lines {}
                foreach action [my actions {*}$args] {
                    set style [expr {[lindex $action 1] eq "destructive" ? "destructive" : "normal"}]
                    lappend lines "$style\t[string map {\t { } \n { }} [lindex $action 0]]"
                }
                return [join $lines \n]
            }
            swiped {
                lassign $args section row index
                set label [lindex [my actions $section $row] $index 0]
                my swiped $section $row $label
                return ""
            }
            sections { return [my sections] }
            rows { return [my rows {*}$args] }
            title { return [my title {*}$args] }
            cell { my cell {*}$args $Cell; return "" }
            select { my select {*}$args; return "" }
        }
        return ""
    }
    export _query
}

# The cell object of a list: it changes the row that the method cell fills.
oo::class create ztk::ios::Cell {
    variable List
    constructor {list} { set List $list }
    # configure ?-option value ...?: -text, -detail, -indent, -accessory, -symbol.
    method configure {args} {
        if {[llength $args] % 2} {
            return -code error -errorcode [list TK VALUE_MISSING] "value for \"[lindex $args end]\" missing"
        }
        foreach {opt value} $args {
            if {$opt ni {-text -detail -indent -accessory -symbol}} {
                return -code error -errorcode [list TK LOOKUP OPTION $opt] \
                    "unknown option \"$opt\": must be -accessory, -detail, -indent, -symbol, or -text"
            }
            ztk::ios::_view cell [$List _handle] [string range $opt 1 end] $value
        }
        return
    }
}
