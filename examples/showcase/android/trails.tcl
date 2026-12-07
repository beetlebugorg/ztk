# The list of trails: a list screen with a search field. A tap on a
# trail pushes its form (form.tcl).
oo::class create TrailList {
    superclass ztk::android::ListScreen
    variable shown
    constructor {} {
        set shown $::trails::list
        next -title Trails -search 1
    }
    method rows {section} { llength $shown }
    method cell {section row cell} {
        lassign [lindex $shown $row] name detail symbol
        $cell configure -text $name -detail $detail -symbol $symbol -accessory disclosure
    }
    method search {text} {
        set shown [lsearch -all -inline -nocase -glob $::trails::list *$text*]
        my reload
    }
    method select {section row} {
        my push [TrailForm new [lindex $shown $row 0]]
    }
}
