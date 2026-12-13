# The Layers panel: a tree of the shapes, the top shape first. A group is
# a row that opens to its shapes, with the place of its top shape. Each
# row has two columns: the eye shows or hides the shape or the group,
# and the lock stops a click on the canvas from taking it (the item
# state disabled). A change of the eye or the lock is one step of the
# history.
#
# The tree follows the canvas in two ways. When the shapes or the groups
# change, it is made again. When only the selection changes, it keeps its
# rows and changes only its selection, so the arrow keys go on from the
# row with the focus.
namespace eval vector::layers {
    variable tree ""
    variable shape ""    ;# the shapes and the groups that the rows show
    variable busy 0      ;# 1 while the tree sets its selection itself
    variable held {}     ;# the rows of the tree that the canvas cannot select (locked or hidden)
    variable picked {}   ;# the shapes that the last pick of the tree selected
}

# Makes the tree in the frame W, the body of the panel.
proc vector::layers::create {w} {
    variable tree $w.tree
    ttk::treeview $tree -columns {eye lock} -selectmode extended -height 8 \
        -yscrollcommand [list $w.sb set]
    ttk::scrollbar $w.sb -orient vertical -command [list $tree yview] -takefocus 0
    $tree heading #0 -text Name -anchor w
    $tree heading eye -text Show
    $tree heading lock -text Lock
    $tree column #0 -stretch 1 -width 120
    $tree column eye -stretch 0 -width 44 -anchor center
    $tree column lock -stretch 0 -width 40 -anchor center
    $tree tag configure hidden -foreground #8b95a3
    bind $tree <<TreeviewSelect>> vector::layers::pick
    bind $tree <ButtonPress-1> {vector::layers::press %x %y}
    bind $tree <Double-Button-1> {vector::layers::rename %x %y}
    bind $tree <Key-h> {vector::layers::key eye}
    bind $tree <Key-l> {vector::layers::key lock}
    bind $tree <Key-F2> {vector::layers::key name}
    bind $tree <Key-Return> {vector::layers::key name}
    grid $tree -row 0 -column 0 -sticky nsew
    grid $w.sb -row 0 -column 1 -sticky ns
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 0 -weight 1
    return $w
}

# The groups of shape ID, the outer group first. A group that holds a
# group is newer, so its number is higher.
proc vector::layers::chain {c id} {
    lsort -decreasing -dictionary [vector::doc::groups $c $id]
}

# The text of a row of shape ID.
proc vector::layers::label {c id} {
    set type [$c type $id]
    set name [dict get {rectangle Rectangle oval Ellipse line Line polygon Polygon text Text} $type]
    if {$type eq "text"} { append name " “[string range [$c itemcget $id -text] 0 15]”" }
    return $name
}

# The shapes of a row: the shape, or each shape of the group.
proc vector::layers::shapes {c row} {
    if {[string match g:* $row]} {
        return [$c find withtag [string range $row 2 end]]
    }
    return [string range $row 2 end]
}

# The eye and the lock of a row: each of its shapes hidden, or each of
# its shapes locked.
proc vector::layers::marks {c ids} {
    set hidden 1
    set locked 1
    foreach id $ids {
        set st [$c itemcget $id -state]
        if {$st ne "hidden"} { set hidden 0 }
        if {$st ne "disabled"} { set locked 0 }
    }
    return [list [expr {$hidden ? "○" : "●"}] [expr {$locked ? "■" : "□"}] $hidden]
}

# Makes the rows again when the shapes or the groups changed, else only
# sets the selection and the marks.
proc vector::layers::sync {} {
    variable tree
    variable shape
    variable busy
    if {$tree eq "" || ![winfo exists $tree]} return
    set c $::vector::c
    set ids [lreverse [$c find withtag shape]]
    set now [lmap id $ids { list $id [chain $c $id] [$c type $id] }]
    if {$now ne $shape} {
        set shape $now
        set open [lmap r [$tree children {}] { if {[$tree item $r -open]} { set r } else continue }]
        $tree delete [$tree children {}]
        foreach id $ids {
            set parent {}
            foreach g [chain $c $id] {
                set row g:$g
                if {![$tree exists $row]} {
                    $tree insert $parent end -id $row -text [vector::doc::name $g] -open [expr {$row in $open}]
                }
                set parent $row
            }
            $tree insert $parent end -id s:$id -text [label $c $id]
        }
    }
    marksAll $c {}
    set sel [ztk::canvas selection $c]
    set rows [lsort -unique [lmap id $sel { if {"shape" ni [$c gettags $id]} continue; row $c $id $sel }]]
    # A locked or hidden row that the user went to with the keys or the
    # pointer stays marked, so the place in the tree shows; the canvas
    # does not select its shapes. A selection of the canvas from
    # elsewhere ends it.
    variable held
    variable picked
    if {[lsort -integer $sel] eq $picked} { lappend rows {*}$held } else { set held {} }
    set rows [lmap r [lsort -unique $rows] { if {[$tree exists $r]} { set r } else continue }]
    if {[lsort $rows] ne [lsort [$tree selection]]} {
        set busy 1
        $tree selection set $rows
        if {[llength $rows] && [$tree focus] ni $rows} { $tree focus [lindex $rows 0] }
        if {[llength $rows]} { $tree see [lindex $rows 0] }
        update idletasks
        set busy 0
    }
}

# The row of a selected shape ID: its outer group when the selection SEL
# has each shape of that group, else the row of the shape.
proc vector::layers::row {c id sel} {
    foreach g [chain $c $id] {
        set all 1
        foreach m [$c find withtag $g] { if {$m ni $sel} { set all 0; break } }
        if {$all} { return g:$g }
    }
    return s:$id
}

# Sets the eye and the lock of each row under PARENT.
proc vector::layers::marksAll {c parent} {
    variable tree
    foreach row [$tree children $parent] {
        lassign [marks $c [shapes $c $row]] eye lock hidden
        $tree set $row eye $eye
        $tree set $row lock $lock
        $tree item $row -tags [expr {$hidden ? "hidden" : ""}]
        marksAll $c $row
    }
}

# A choice in the tree selects its shapes on the canvas; a group row
# selects each shape of the group.
proc vector::layers::pick {} {
    variable tree
    variable busy
    if {$busy} return
    set c $::vector::c
    variable held {}
    variable picked
    set ids {}
    foreach row [$tree selection] {
        set free [lmap id [shapes $c $row] { if {[$c itemcget $id -state] eq ""} { set id } else continue }]
        if {![llength $free]} { lappend held $row }
        lappend ids {*}$free
    }
    set picked [lsort -unique -integer $ids]
    ztk::canvas selection $c set $picked
}

# A click on the eye or the lock of a row changes it, and keeps the
# selection as it is.
proc vector::layers::press {x y} {
    variable tree
    set row [$tree identify item $x $y]
    set col [$tree identify column $x $y]
    if {$row eq "" || $col ni {#1 #2}} return
    toggle $row [expr {$col eq "#1" ? "eye" : "lock"}]
    return -code break
}

# The keys of the tree for the row with the focus: H shows or hides it,
# L locks or unlocks it, and F2 or Return renames a group.
proc vector::layers::key {what} {
    variable tree
    set row [$tree focus]
    if {$row eq ""} return
    if {$what eq "name"} {
        if {[string match g:* $row]} { rename $row }
        return -code break
    }
    toggle $row $what
    return -code break
}

# Shows or hides (WHAT eye) or locks or unlocks (WHAT lock) the shapes of
# ROW, as one step of the history.
proc vector::layers::toggle {row what} {
    set c $::vector::c
    set ids [shapes $c $row]
    lassign [marks $c $ids] eye lock hidden
    if {$what eq "eye"} {
        set to [expr {$hidden ? "" : "hidden"}]
        set step [expr {$hidden ? "Show" : "Hide"}]
    } else {
        set to [expr {$lock eq "■" ? "" : "disabled"}]
        set step [expr {$lock eq "■" ? "Unlock" : "Lock"}]
    }
    foreach id $ids { $c itemconfigure $id -state $to }
    # A hidden or a locked shape leaves the selection.
    if {$to ne ""} {
        ztk::canvas selection $c set [lmap id [ztk::canvas selection $c] { if {$id in $ids} continue; set id }]
    }
    $c history mark $step
    sync
}

# A double-click on the name of a group (X Y), or F2 on its row (ROW),
# puts a field over it; Return or a
# click away gives the group the new name, and Escape leaves it.
proc vector::layers::rename {args} {
    variable tree
    if {[llength $args] == 2} {
        lassign $args x y
        set row [$tree identify item $x $y]
        if {![string match g:* $row] || [$tree identify column $x $y] ne "#0"} return
    } else {
        set row [lindex $args 0]
        $tree see $row
        update idletasks
    }
    lassign [$tree bbox $row #0] bx by bw bh
    # The text starts after the indent and the arrow of the row.
    set indent [expr {([llength [ancestors $row]] + 1) * 20}]
    set e $tree.name
    destroy $e
    ttk::entry $e
    $e insert 0 [$tree item $row -text]
    $e selection range 0 end
    place $e -x [expr {$bx + $indent}] -y $by -width [expr {max(60, $bw - $indent)}] -height $bh
    focus $e
    bind $e <Return> [list vector::layers::named $row 1]
    bind $e <KP_Enter> [list vector::layers::named $row 1]
    bind $e <FocusOut> [list vector::layers::named $row 1]
    bind $e <Escape> [list vector::layers::named $row 0]
    return -code break
}

# The parents of ROW in the tree.
proc vector::layers::ancestors {row} {
    variable tree
    set out {}
    while {[set row [$tree parent $row]] ne ""} { lappend out $row }
    return $out
}

# Ends a rename of ROW: with KEEP the group takes the text of the field.
proc vector::layers::named {row keep} {
    variable tree
    set e $tree.name
    if {![winfo exists $e]} return
    set text [$e get]
    destroy $e
    focus $tree
    if {!$keep || ![$tree exists $row]} return
    set tag [string range $row 2 end]
    $tree item $row -text [vector::doc::name $tag $text]
    # A new name is a change of the document.
    $::vector::file modified 1
}
