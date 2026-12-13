# The document. The shapes are the items of the canvas with the tag
# `shape`, so the canvas is the model: `find`, `coords`, `itemcget`, the
# history, and the export all work on it. This file makes new shapes in
# the style of the panel, and turns the shapes into the text of a file
# and back.
namespace eval vector::doc {
    # The first words of a file. Version 2 holds canvas items; version 1
    # was the format of the single-file example before it.
    variable magic {ztk-vector 2}
    # The names that the user gave the groups: a dict of tag and name.
    variable names {}
    # The options of each item type that a file keeps.
    variable keep {
        rectangle {-fill -outline -width -opacity -transform -state}
        oval {-fill -outline -width -opacity -transform -state}
        polygon {-fill -outline -width -opacity -transform -smooth -state}
        line {-fill -width -opacity -transform -smooth -capstyle -joinstyle -state}
        text {-text -fill -font -anchor -opacity -transform -state}
    }
    # The tools that make each item type.
    variable types {
        rect rectangle ellipse oval line line polyline line free line
        polygon polygon text text
    }
}

# Makes a shape of TOOL on canvas C with the coordinates XY and the style
# STYLE (a dict of fill, stroke, width, and opacity from 0 to 100), and
# gives its id. A line has no fill: its color is the stroke.
proc vector::doc::add {c tool xy style {text ""}} {
    variable types
    dict with style {}
    set o [list -opacity [expr {$opacity / 100.0}]]
    switch -- $tool {
        line - polyline { lappend o -fill $stroke -width $width -capstyle round -joinstyle round }
        free { lappend o -fill $stroke -width $width -capstyle round -joinstyle round -smooth 1 }
        text { lappend o -text $text -fill [expr {$fill eq "" ? $stroke : $fill}] -anchor nw -font {Inter 13} }
        default { lappend o -fill $fill -outline $stroke -width $width }
    }
    return [$c create [dict get $types $tool] {*}$xy {*}$o -tags shape]
}

# The style of shape ID, in the form of `add`.
proc vector::doc::style {c id} {
    set line [expr {[$c type $id] eq "line"}]
    set fill [expr {$line ? "" : [$c itemcget $id -fill]}]
    set stroke [expr {$line ? [$c itemcget $id -fill] : ([$c type $id] eq "text" ? "" : [$c itemcget $id -outline])}]
    set width [expr {[$c type $id] eq "text" ? 0 : round([$c itemcget $id -width])}]
    return [dict create fill $fill stroke $stroke width $width opacity [expr {round([$c itemcget $id -opacity] * 100)}]]
}

# Sets one key of the style on the shapes IDS: fill, stroke, width, or
# opacity. A line takes the stroke as its color and has no fill.
proc vector::doc::restyle {c ids key value} {
    foreach id $ids {
        set type [$c type $id]
        switch -- $key {
            fill { if {$type ne "line"} { $c itemconfigure $id -fill $value } }
            stroke {
                if {$type eq "line"} { $c itemconfigure $id -fill $value } elseif {$type ne "text"} { $c itemconfigure $id -outline $value }
            }
            width { if {$type ne "text"} { $c itemconfigure $id -width $value } }
            opacity { $c itemconfigure $id -opacity [expr {$value / 100.0}] }
        }
    }
}

# The name of the group TAG, as the Layers panel shows it: the name that
# the user gave, else "Group N". With NAME, gives the group that name; an
# empty NAME takes it away.
proc vector::doc::name {tag args} {
    variable names
    if {[llength $args]} {
        set n [string trim [lindex $args 0]]
        if {$n eq ""} { dict unset names $tag } else { dict set names $tag $n }
    }
    if {[dict exists $names $tag]} { return [dict get $names $tag] }
    return "Group [string range $tag 6 end]"
}

# The text of the drawing on C: a first line with the size W by H of the
# page, a line `names DICT` with the names of the groups when there is
# one, then one line for each shape from the bottom to the top: its type,
# its coordinates, its options, and its groups.
proc vector::doc::text {c w h} {
    variable magic
    variable names
    set out "$magic $w $h\n"
    # Only the names of groups that are in the drawing.
    set kept {}
    dict for {tag n} $names { if {[llength [$c find withtag $tag]]} { dict set kept $tag $n } }
    if {[dict size $kept]} { append out [list names $kept] \n }
    foreach id [$c find withtag shape] {
        append out [list [$c type $id] [$c coords $id] [options $c $id] [groups $c $id]] \n
    }
    return $out
}

# Puts the shapes of TEXT on C in place of its shapes, and gives the size
# of the page. Each line is checked first, so a bad file leaves the
# drawing as it was.
proc vector::doc::read {c text} {
    variable magic
    variable keep
    set lines [split [string trim $text] \n]
    lassign [lindex $lines 0] m1 m2 w h
    if {"$m1 $m2" ne $magic || ![string is double -strict $w] || ![string is double -strict $h]} {
        error "this is not a drawing of Vector"
    }
    set shapes {}
    set named {}
    foreach line [lrange $lines 1 end] {
        if {![catch {llength $line} n] && $n == 2 && [lindex $line 0] eq "names"} {
            if {[catch {dict size [lindex $line 1]}]} { error "a bad line in the drawing: [string range $line 0 40]" }
            set named [lindex $line 1]
            continue
        }
        if {[catch {llength $line} n] || $n != 4 || ![dict exists $keep [lindex $line 0]]} {
            error "a bad line in the drawing: [string range $line 0 40]"
        }
        lassign $line type xy opts groups
        foreach {o v} $opts {
            if {$o ni [dict get $keep $type]} { error "a bad option of $type in the drawing: $o" }
        }
        lappend shapes $line
    }
    $c delete shape
    variable names $named
    foreach s $shapes {
        lassign $s type xy opts groups
        $c create $type {*}$xy {*}$opts -tags [list shape {*}$groups]
    }
    return [list $w $h]
}

# A copy of shape ID at the top, with the options that a file keeps.
proc vector::doc::copy {c id} {
    return [$c create [$c type $id] {*}[$c coords $id] {*}[options $c $id] -tags shape]
}

# The options of shape ID that a file keeps, as a list of pairs.
proc vector::doc::options {c id} {
    variable keep
    set opts {}
    foreach o [dict get $keep [$c type $id]] { lappend opts $o [$c itemcget $id $o] }
    return $opts
}

# The group tags of shape ID. A group is a tag `group:N` on each member,
# so `ztk::canvas select -groups group:*` selects them together.
proc vector::doc::groups {c id} {
    return [lsearch -all -inline -glob [$c gettags $id] group:*]
}

# Puts the shapes IDS in a new group and gives its tag.
proc vector::doc::group {c ids} {
    set n 0
    foreach id [$c find withtag shape] {
        foreach g [groups $c $id] { set n [expr {max($n, [string range $g 6 end])}] }
    }
    set tag group:[incr n]
    foreach id $ids { $c addtag $tag withtag $id }
    return $tag
}

proc vector::doc::ungroup {c ids} {
    foreach id $ids {
        foreach g [groups $c $id] { $c dtag $id $g }
    }
}
