# A trail log for a phone: a large title, a search field, a segmented
# control, a list of trails, a switch, and a tab bar, with sample data.
# tools/showcase-shots.tcl takes its pictures at 390x844 on a touch screen.
set dir [file dirname [file normalize [info script]]]
foreach f {data.tcl row.tcl tabbar.tcl} { source [file join $dir $f] }

wm title . Trails
set ::show All
set ::tab Trails
set ::offline 1

ttk::frame .top -padding {18 22 18 8}
ttk::label .top.title -text Trails -font {TkHeadingFont 30 bold}
ttk::entry .top.find -font {TkDefaultFont 16}
.top.find insert 0 "Search trails"
ttk::frame .top.seg
foreach v {All Saved Nearby} {
    set b .top.seg.[string tolower $v]
    ttk::radiobutton $b -text $v -value $v -variable ::show -style Toolbutton
    pack $b -side left -fill x -expand 1
}
pack .top.title -anchor w -pady {0 10}
pack .top.find .top.seg -fill x -pady 4
pack .top -side top -fill x

TabBar new .tabs ::tab {Trails Map Saved Profile}
pack .tabs -side bottom -fill x
pack [ttk::separator .sep] -side bottom -fill x

ttk::frame .list -padding {10 4}
pack .list -fill both -expand 1
set i 0
foreach t $::trails::list {
    TrailRow new .list.r$i {*}$t
    pack .list.r$i -fill x
    incr i
}
ttk::frame .list.off -padding {14 14}
ttk::label .list.off.l -text "Offline maps" -font {TkDefaultFont 16}
ttk::checkbutton .list.off.s -style Switch.TCheckbutton -variable ::offline
pack .list.off.l -side left
pack .list.off.s -side right
pack .list.off -fill x -pady {10 0}
