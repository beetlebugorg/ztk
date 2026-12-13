# The Arrange panel: the buttons of the order and of the groups of the
# selection. Each button calls the action of the same name, as the menu
# Arrange does. lib/ui/dock.tcl holds the panel.
namespace eval vector::arrange {}

# Makes the buttons in the frame W, the body of the panel.
proc vector::arrange::create {w} {
    foreach {name icon action} {front raise raise back lower lower group group group ungroup ungroup ungroup} {
        ttk::button $w.$name -image [vector::icons::get $icon] -style Toolbutton \
            -command vector::edit::$action
        vector::keys::tip $w.$name $action
        pack $w.$name -side left -padx {0 4}
    }
    return $w
}
