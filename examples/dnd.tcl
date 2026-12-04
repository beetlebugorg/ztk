# Drag and drop: drag a task from one list to the other, or drop files
# or text from the desktop or another app on the box at the bottom.
# ztk only: it uses ztk::style and ztk::class, which Tk does not have. tests/shots.sh does not run it in wish.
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

# The colors come from the theme, so the window follows the light and
# the dark scheme. The class drop marks a target while a drag is over it.
ztk::style add {
    .dropbox { background-color: var(--field-bg); border: 1px solid var(--border); border-radius: var(--radius); }
    .drop { background-color: var(--ring-soft); border: 2px solid var(--accent); }
}
label .box -text "Drop files or text here" -height 4 -justify left
ztk::class .box add dropbox
pack .box -fill both -expand 1 -padx 18 -pady 12

set ::from {}
foreach lb {.lists.todo .lists.done} {
    tkdnd::drop_target register $lb DND_Text
    bind $lb <ButtonPress-1> {set ::from [list %W [%W nearest %y]]}
    bind $lb <B1-Motion> {startDrag}
    bind $lb <<DropEnter>> {ztk::class %W add drop}
    bind $lb <<DropLeave>> {ztk::class %W remove drop}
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
bind .box <<DropEnter>> {ztk::class .box add drop}
bind .box <<DropLeave>> {ztk::class .box remove drop}
bind .box <<Drop:DND_Text>> {.box configure -text "Text: [string range %D 0 60]"}
bind .box <<Drop:DND_Files>> {
    set lines {}
    foreach path %D {
        set data [ztk::dnd read $path]
        lappend lines "[lindex [split $path /] end]: [string length $data] bytes"
    }
    .box configure -text [join $lines \n]
}
