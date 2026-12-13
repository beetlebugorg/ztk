# The commands of the Edit and Arrange menus. Each one is a step of the
# canvas history, so Undo takes back a whole command. The selection is
# the tag `selected` of `ztk::canvas select`.
namespace eval vector::edit {}

proc vector::edit::canvas {} { return $::vector::c }

proc vector::edit::selection {} { return [ztk::canvas selection [canvas]] }

# Runs SCRIPT on the selection when there is one, and closes a step LABEL.
proc vector::edit::step {label script} {
    set c [canvas]
    if {![llength [selection]]} return
    uplevel 1 $script
    $c history mark $label
    ztk::canvas selection $c set [selection]
}

proc vector::edit::undo {} { [canvas] history undo; vector::panel::sync }
proc vector::edit::redo {} { [canvas] history redo; vector::panel::sync }

proc vector::edit::delete {} {
    set c [canvas]
    step Delete { $c delete selected }
}

proc vector::edit::selectAll {} {
    ztk::canvas selection [canvas] set shape
}

# A copy of the selection, 10 units down and to the right, as the new
# selection. The copies are in no group.
proc vector::edit::duplicate {} {
    set c [canvas]
    set new [lmap id [selection] { vector::doc::copy $c $id }]
    if {![llength $new]} return
    foreach id $new { $c move $id 10 10 }
    $c history mark Duplicate
    ztk::canvas selection $c set $new
}

proc vector::edit::nudge {dx dy} {
    set c [canvas]
    step Move { $c move selected $dx $dy }
}

proc vector::edit::raise {} {
    set c [canvas]
    step "Bring to Front" { $c raise selected }
}

proc vector::edit::lower {} {
    set c [canvas]
    step "Send to Back" { $c lower selected }
}

proc vector::edit::group {} {
    set c [canvas]
    if {[llength [selection]] < 2} return
    step Group { vector::doc::group $c [selection] }
}

proc vector::edit::ungroup {} {
    set c [canvas]
    step Ungroup { vector::doc::ungroup $c [selection] }
}
