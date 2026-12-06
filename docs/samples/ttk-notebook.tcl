# The sample of ttk-notebook on its reference page and in the search (tools/samples.tcl).
# size: 280x170
ttk::notebook .n
foreach t {General Display Sound} {
    set f [ttk::frame .n.[string tolower $t] -padding 10]
    .n add $f -text $t
}
ttk::checkbutton .n.general.a -text "Open at login" -variable ::login
ttk::checkbutton .n.general.b -text "Check for updates" -variable ::upd
set ::upd 1
pack .n.general.a .n.general.b -anchor w
.n tab 2 -state disabled
pack .n -fill both -expand 1 -padx 12 -pady 12
