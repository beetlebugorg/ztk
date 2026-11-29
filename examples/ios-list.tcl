# A list screen with the native views of iOS: two sections of fruit, and
# a detail screen for each row. docs/commands/ios.md shows it. Run it in
# the iOS Simulator:
#
#   ztk --ios examples/ios-list.tcl

oo::class create Fruit {
    superclass ztk::ios::ListScreen
    variable names
    constructor {} {
        set names {{Apples Pears Plums} {Cherries Figs}}
        next -title Fruit
    }
    method sections {} { llength $names }
    method rows {section} { llength [lindex $names $section] }
    method title {section} { lindex {Orchard Berries} $section }
    method cell {section row cell} {
        $cell configure -text [lindex $names $section $row] -symbol leaf -accessory disclosure
    }
    method select {section row} {
        set name [lindex $names $section $row]
        set detail [ztk::ios::Screen new -title $name]
        $detail add label -text "$name are in season."
        my push $detail
    }
}
ztk::ios::app root [ztk::ios::NavigationStack new [Fruit new]]
