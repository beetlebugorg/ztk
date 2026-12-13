# The keyboard shortcuts and the menus. One table of `ztk::shortcut`
# gives each command its keys, its binding, the text of its menu entry,
# and the text of its tooltip, so the three never disagree. Primary is
# Command on macOS and Control elsewhere.
namespace eval vector::keys {
    # action, keys, label, and command
    variable table {
        new        Primary+N       New              {$::vector::file new}
        open       Primary+O       Open…            {$::vector::file open}
        save       Primary+S       Save             {$::vector::file save}
        saveas     Shift+Primary+S "Save As…"       {$::vector::file saveas}
        undo       Primary+Z       Undo             vector::edit::undo
        redo       {Shift+Primary+Z Primary+Y} Redo vector::edit::redo
        duplicate  Primary+D       Duplicate        vector::edit::duplicate
        delete     {Delete BackSpace} Delete        vector::edit::delete
        selectall  Primary+A       "Select All"     vector::edit::selectAll
        raise      Shift+Primary+bracketright "Bring to Front" vector::edit::raise
        lower      Shift+Primary+bracketleft  "Send to Back"   vector::edit::lower
        group      Primary+G       Group            vector::edit::group
        ungroup    Shift+Primary+G Ungroup          vector::edit::ungroup
        zoomin     Primary+equal   "Zoom In"        {vector::view::zoom $::vector::c 1.25}
        zoomout    Primary+minus   "Zoom Out"       {vector::view::zoom $::vector::c 0.8}
        fit        Primary+0       "Fit Page"       {vector::view::fit $::vector::c}
    }
}

proc vector::keys::create {} {
    variable table
    foreach {action keys label cmd} $table {
        ztk::shortcut add $action $keys -label $label -command [list uplevel #0 $cmd]
    }
    foreach {tool label key} $::vector::tools::list {
        ztk::shortcut add tool.$tool $key -label $label -command [list vector::window::tool $tool]
    }
    ztk::shortcut bind .
}

# The tooltip of a widget: the label of ACTION and its keys.
proc vector::keys::tip {w action} {
    ztk::tooltip $w [ztk::shortcut tip $action]
}

# A menu entry of ACTION, with its label and the text of its keys.
proc vector::keys::menuEntry {m action} {
    variable table
    set i [lsearch -exact $table $action]
    $m add command -label [lindex $table [expr {$i + 2}]] \
        -accelerator [ztk::shortcut accelerator $action] -command [list ztk::shortcut invoke $action]
}

proc vector::keys::menus {} {
    menu .menubar -tearoff 0
    . configure -menu .menubar
    foreach {name label entries} {
        file File {new open recent - save saveas - exportsvg exportpdf exportpng}
        edit Edit {undo redo - duplicate delete selectall}
        arrange Arrange {raise lower - group ungroup}
        view View {zoomin zoomout fit - rulers grid snap smart - properties arrange layers dockleft - console}
    } {
        set m .menubar.$name
        menu $m -tearoff 0
        .menubar add cascade -label $label -menu $m -underline 0
        foreach e $entries {
            switch -- $e {
                - { $m add separator }
                recent {
                    # ztk::documents fills the menu at each change of the list.
                    menu $m.recent -tearoff 0
                    $m add cascade -label "Open Recent" -menu $m.recent
                    ztk::documents recent menu $m.recent
                }
                exportsvg - exportpdf - exportpng {
                    set kind [string range $e 6 end]
                    $m add command -label "Export [string toupper $kind]…" -command [list vector::files::export $kind]
                }
                rulers - grid - snap - smart {
                    set text [dict get {rulers Rulers grid Grid snap "Snap to Grid" smart "Smart Guides"} $e]
                    $m add checkbutton -label $text -variable ::vector::view::show($e) \
                        -command {vector::view::apply $::vector::c}
                }
                properties - arrange - layers {
                    $m add checkbutton -label [dict get $::vector::dock::titles $e] \
                        -variable ::vector::dock::shown($e) -command vector::dock::layout
                }
                dockleft {
                    $m add checkbutton -label "Panels at the Left" -variable ::vector::dock::side \
                        -onvalue left -offvalue right -command vector::dock::layout
                }
                console {
                    $m add checkbutton -label Console \
                        -variable ::vector::window::show($e) -command vector::window::apply
                }
                default { menuEntry $m $e }
            }
        }
    }
    bind $::vector::c <Button-3> {tk_popup .menubar.arrange %X %Y}
}
