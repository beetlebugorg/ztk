# The properties panel: the fill, the stroke, the width, and the opacity
# of the next shape and of the selection, the buttons of Arrange, and the
# list of the shapes. A change of a property is one step of the history.
namespace eval vector::panel {
    variable fill #60a5fa
    variable stroke #1e3a8a
    variable width 2
    variable opacity 100
    variable swatches {"" #1e293b #ef4444 #f59e0b #22c55e #60a5fa #a855f7}
    variable rows {}       ;# the shape id of each row of the list
}

# The style of the next shape, for `vector::doc::add`.
proc vector::panel::style {} {
    variable fill
    variable stroke
    variable width
    variable opacity
    return [dict create fill $fill stroke $stroke width $width opacity $opacity]
}

proc vector::panel::create {w} {
    variable list $w.list
    ttk::frame $w -padding {12 10} -width 200
    ztk::class $w add sidebar
    set r 0
    foreach {key label} {fill Fill stroke Stroke} {
        heading $w.h$key $label
        ttk::entry $w.$key -textvariable ::vector::panel::$key -width 10
        bind $w.$key <Return> [list vector::panel::apply $key]
        bind $w.$key <FocusOut> [list vector::panel::apply $key]
        swatchRow $w.s$key $key
        grid $w.h$key -row $r -column 0 -columnspan 2 -sticky w -pady {0 4}
        grid $w.$key -row [incr r] -column 0 -sticky ew
        grid $w.s$key -row [incr r] -column 0 -columnspan 2 -sticky w -pady {6 12}
        incr r
    }
    heading $w.hw Width
    ttk::spinbox $w.width -from 0 -to 16 -increment 1 -width 4 \
        -textvariable ::vector::panel::width -command {vector::panel::apply width}
    bind $w.width <Return> {vector::panel::apply width}
    heading $w.ho Opacity
    ttk::scale $w.opacity -from 0 -to 100 -variable ::vector::panel::opacity \
        -command {vector::panel::apply opacity}
    bind $w.opacity <ButtonRelease-1> {$::vector::c history mark Opacity}
    ttk::label $w.ov -textvariable ::vector::panel::opacity -width 4 -anchor e
    grid $w.hw -row $r -column 0 -sticky w -pady {0 4}
    grid $w.width -row [incr r] -column 0 -sticky w -pady {0 12}
    grid $w.ho -row [incr r] -column 0 -sticky w -pady {0 4}
    grid $w.opacity -row [incr r] -column 0 -sticky ew
    grid $w.ov -row $r -column 1 -sticky e -padx {6 0}
    heading $w.ha Arrange
    ttk::frame $w.arrange
    foreach {name icon action} {front raise raise back lower lower group group group ungroup ungroup ungroup} {
        ttk::button $w.arrange.$name -image [vector::icons::get $icon] -style Toolbutton \
            -command vector::edit::$action
        vector::keys::tip $w.arrange.$name $action
        pack $w.arrange.$name -side left -padx {0 4}
    }
    grid $w.ha -row [incr r] -column 0 -sticky w -pady {12 4}
    grid $w.arrange -row [incr r] -column 0 -columnspan 2 -sticky w
    heading $w.hl Shapes
    listbox $w.list -height 4 -selectmode extended -exportselection 0 -activestyle none
    bind $w.list <<ListboxSelect>> [list vector::panel::pick $w.list]
    grid $w.hl -row [incr r] -column 0 -sticky w -pady {12 4}
    grid $w.list -row [incr r] -column 0 -columnspan 2 -sticky nsew
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w $r -weight 1
    return $w
}

proc vector::panel::heading {w text} {
    ttk::label $w -text $text
    ztk::class $w add heading
}

# A row of swatches on a small canvas. The first one is "none".
proc vector::panel::swatchRow {w key} {
    variable swatches
    canvas $w -width [expr {[llength $swatches] * 22}] -height 20 -highlightthickness 0 -borderwidth 0
    set x 1
    foreach color $swatches {
        set i [$w create rectangle $x 1 [expr {$x + 18}] 19 -fill [expr {$color eq "" ? "#ffffff" : $color}] -outline #8b95a3]
        if {$color eq ""} { $w create line [expr {$x + 2}] 17 [expr {$x + 16}] 3 -fill #ef4444 -width 1.5 }
        $w bind $i <Button-1> [list vector::panel::apply $key $color]
        incr x 22
    }
}

# Sets KEY of the style, to VALUE for a swatch, and gives it to the
# selected shapes as one step. A drag of the opacity scale is one step:
# its release closes it.
proc vector::panel::apply {key args} {
    variable $key
    if {$key in {fill stroke} && [llength $args]} { set $key [lindex $args 0] }
    if {$key in {width opacity}} { set $key [expr {round([set $key])}] }
    set c $::vector::c
    set ids [ztk::canvas selection $c]
    if {![llength $ids]} return
    vector::doc::restyle $c $ids $key [set $key]
    if {$key ne "opacity"} { $c history mark [string totitle $key] }
}

# The panel follows the first selected shape, and the list follows the
# shapes. `ztk::canvas select -command` and an undo call it.
proc vector::panel::sync {args} {
    variable rows
    variable list
    set c $::vector::c
    set sel [ztk::canvas selection $c]
    if {[llength $sel]} {
        dict for {k v} [vector::doc::style $c [lindex $sel 0]] { variable $k; set $k $v }
    }
    set l $list
    set rows [lreverse [$c find withtag shape]]
    $l delete 0 end
    foreach id $rows {
        set groups [vector::doc::groups $c $id]
        $l insert end "[string totitle [$c type $id]] $id[expr {[llength $groups] ? "  ($groups)" : ""}]"
        if {$id in $sel} { $l selection set end }
    }
}

proc vector::panel::pick {l} {
    variable rows
    ztk::canvas selection $::vector::c set [lmap i [$l curselection] { lindex $rows $i }]
}
