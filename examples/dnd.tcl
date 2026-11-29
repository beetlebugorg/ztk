# Drag and drop: drag a task from one list to the other, or drop files
# or text from the desktop or another app on the box at the bottom.
wm title . "Drag and drop"
ttk::frame .lists -padding {12 12 12 0}
ttk::label .lists.l1 -text "To do"
ttk::label .lists.l2 -text "Done"
listbox .lists.todo -height 6 -width 22 -exportselection 0
listbox .lists.done -height 6 -width 22 -exportselection 0
.lists.todo insert end "Write the report" "Call the bank" "Water the plants" "Book the tickets"
grid .lists.l1 .lists.l2 -sticky w -padx 6
grid .lists.todo .lists.done -padx 6 -pady 4
pack .lists -fill x

label .box -text "Drop files or text here" -height 4 -relief groove -background white -justify left
pack .box -fill x -padx 18 -pady 12

set ::from {}
foreach lb {.lists.todo .lists.done} {
    tkdnd::drop_target register $lb DND_Text
    bind $lb <ButtonPress-1> {set ::from [list %W [%W nearest %y]]}
    bind $lb <B1-Motion> {startDrag}
    bind $lb <<DropEnter>> {%W configure -background lightyellow}
    bind $lb <<DropLeave>> {%W configure -background white}
    bind $lb <<Drop:DND_Text>> {
        if {"%W" ne [lindex $::from 0]} { %W insert end %D; set ::moved 1 }
    }
}

proc startDrag {} {
    lassign $::from lb index
    if {$lb eq "" || [$lb size] == 0} return
    set ::moved 0
    ztk::dnd drag $lb -text [$lb get $index] -move 1 -command [list endDrag $lb $index]
}

# The target inserts the item. The source deletes it after a move.
proc endDrag {lb index action} {
    if {$action eq "move" && $::moved} { $lb delete $index }
    set ::from {}
}

tkdnd::drop_target register .box
bind .box <<DropEnter>> {.box configure -background lightyellow}
bind .box <<DropLeave>> {.box configure -background white}
bind .box <<Drop:DND_Text>> {.box configure -text "Text: [string range %D 0 60]"}
bind .box <<Drop:DND_Files>> {
    set lines {}
    foreach path %D {
        set data [ztk::dnd read $path]
        lappend lines "[lindex [split $path /] end]: [string length $data] bytes"
    }
    .box configure -text [join $lines \n]
}
