# Makes the numbers, the outputs, and the pictures of docs/why-ztk.md.
# tools/site-prepare.tcl runs it with ztk --headless at each build, so the
# page cannot go out of date:
#
#   ztk --headless --scale 2 --allow file,channels docs/why/measure.tcl FOLDER
#
# It writes FOLDER/values.tsv (NAME, a tab, and the value with each
# newline as \n) and the pictures FOLDER/NAME.png.
set out [lindex $argv 0]
file mkdir $out
set values {}
proc value {name v} { lappend ::values "$name\t[string map [list \\ \\\\ \n \\n] $v]" }
proc png {name path} {
    set f [open [file join $::out $name.png] wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot $path]]
    close $f
}
proc ms {us} { format %.1f [expr {$us / 1000.0}] }
set here [file dirname [info script]]
source [file join $here layout-check.tcl]

# One picture of a window, and the time of one draw of it.
source [file join $here form.tcl]
update
png form .
value draw_ms [ms [lindex [time {ztk::snapshot .} 20] 0]]

# The widget tree as data.
set rows {}
foreach row [ztk::tree .] { lappend rows $row }
value tree [join [lrange $rows 0 5] \n]
value tree_count [llength $rows]

# Input as script: type a name, click the button, read the result.
proc center {w} {
    foreach row [ztk::tree .] {
        lassign $row path class x y width height
        if {$path eq $w} { return [list [expr {$x + $width / 2}] [expr {$y + $height / 2}]] }
    }
}
lassign [center .name] x y
ztk::inject . press 1 $x $y
ztk::inject . release 1 $x $y
ztk::inject . text "Ada"
lassign [center .go] x y
ztk::inject . motion $x $y
ztk::inject . press 1 $x $y
ztk::inject . release 1 $x $y
update
value sent $::sent

# A layout fault that the tree finds: a button with less room than it
# asks for, as in the vector example before ztk#769.
toplevel .t
wm geometry .t 220x45
ttk::button .t.save -text "Save the drawing"
ttk::button .t.load -text "Load a drawing"
pack .t.save .t.load -side top -fill x
pack propagate .t 0
update
value fault [join [layout_check .t] \n]
destroy .t

# Style diagnostics: CSS values that have no effect.
set id [ztk::style add {
button { colr: red; }
label { font-weight: bold; }
}]
value diagnostics [join [lmap d [ztk::style diagnostics $id] {join $d ": "}] \n]
ztk::style remove $id

# Each variation as a picture: 8 kinds of widget, each in 5 states.
destroy {*}[winfo children .]
wm geometry . 820x360
set ::on 1; set ::off 0; set ::pick a
set rows {
    {button {-text Save} {-text Save -state active} {-text Save -state disabled} {-text "Save the file"} {-text Save -width 3}}
    {ttk::button {-text Save} {-text Save -state disabled} {-text "Save the file"} {-text Save -width 3} {-text Save -default active}}
    {ttk::checkbutton {-text Notes -variable off} {-text Notes -variable on} {-text Notes -variable off -state disabled} {-text Notes -variable on -state disabled} {-text "Send me the news" -variable on}}
    {ttk::radiobutton {-text A -variable pick -value b} {-text A -variable pick -value a} {-text A -variable pick -value b -state disabled} {-text A -variable pick -value a -state disabled} {-text "Another choice" -variable pick -value a}}
    {ttk::entry {} {-textvariable ::t1} {-textvariable ::t1 -state disabled} {-textvariable ::t1 -state readonly} {-textvariable ::t2}}
    {ttk::combobox {-values {one two}} {-textvariable ::t1} {-textvariable ::t1 -state disabled} {-textvariable ::t1 -state readonly} {-textvariable ::t2}}
    {ttk::scale {-from 0 -to 100 -value 0} {-from 0 -to 100 -value 30} {-from 0 -to 100 -value 70} {-from 0 -to 100 -value 100} {-from 0 -to 100 -value 50 -state disabled}}
    {ttk::progressbar {-value 0} {-value 25} {-value 50} {-value 75} {-value 100}}
}
set ::t1 "ada@example.org"; set ::t2 "a long address that does not fit in the box"
set cells {}
set r 0
foreach row $rows {
    set c 0
    foreach look [lrange $row 1 end] {
        set w .w${r}_$c
        [lindex $row 0] $w {*}$look
        grid $w -row $r -column $c -padx 8 -pady 5 -sticky ew
        lappend cells $w
        incr c
    }
    incr r
}
grid columnconfigure . {0 1 2 3 4} -weight 1 -uniform c
update
wm geometry . 820x[winfo reqheight .]
update
set t [lindex [time {foreach b $cells { ztk::snapshot $b }}] 0]
value sheet_count [llength $cells]
value sheet_ms [ms $t]
png sheet .

set f [open [file join $out values.tsv] w]
puts $f [join $values \n]
close $f
exit
