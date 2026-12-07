# The window of the hero of the home page: one app with the common widgets
# of ztk, so that a reader sees a GUI toolkit at once. The home page shows
# its pictures, docs/site/shots/hero-app-light.png and hero-app-dark.png:
#   ztk --headless [--dark] --scale 2 --size 900x560 --screenshot FILE hero-app.tcl
wm title . "Field notes"
set ::name "Harbor survey"
set ::owner "Team Blue"
set ::kind Survey
set ::days 14
set ::sync 1
set ::alerts 0
set ::share team
set ::done 62

# The toolbar.
ttk::frame .bar -padding {10 8}
ttk::button .bar.new -text "New"
ttk::button .bar.open -text "Open"
ttk::button .bar.save -text "Save" -style Primary.TButton
ttk::entry .bar.find -width 22
.bar.find insert 0 "Search notes"
pack .bar.new .bar.open .bar.save -side left -padx {0 6}
pack .bar.find -side right
pack .bar -side top -fill x
ttk::separator .sep1
pack .sep1 -side top -fill x

# The status bar.
ttk::frame .status -padding {10 6}
ttk::label .status.msg -text "Synced 2 minutes ago"
ttk::progressbar .status.p -length 140 -value 62
pack .status.msg -side left
pack .status.p -side right
pack .status -side bottom -fill x
ttk::separator .sep2
pack .sep2 -side bottom -fill x

ttk::panedwindow .pw -orient horizontal
pack .pw -fill both -expand 1

# The sidebar: a tree of the notebooks.
ttk::treeview .tree -show tree -selectmode browse
.tree column #0 -width 170
.tree insert {} end -id inbox -text "Inbox"
.tree insert {} end -id proj -text "Projects" -open 1
.tree insert proj end -id harbor -text "Harbor survey"
.tree insert proj end -text "Reef count"
.tree insert proj end -text "Tide gauges"
.tree insert {} end -id arch -text "Archive" -open 1
.tree insert arch end -text "2025 season"
.tree selection set harbor
.pw add .tree -weight 0

# The page: tabs with a form.
ttk::notebook .nb
.pw add .nb -weight 1
ttk::frame .nb.g -padding 14
.nb add .nb.g -text "General"
.nb add [ttk::frame .nb.m] -text "Members"
.nb add [ttk::frame .nb.h] -text "History"
set f .nb.g
ttk::label $f.l1 -text "Name"
ttk::entry $f.e1 -textvariable ::name
ttk::label $f.l2 -text "Kind"
ttk::combobox $f.c -textvariable ::kind -values {Survey Count Log} -state readonly
ttk::label $f.l3 -text "Days"
ttk::spinbox $f.s -from 1 -to 90 -textvariable ::days -width 6
ttk::label $f.l4 -text "Share with"
ttk::frame $f.r
ttk::radiobutton $f.r.a -text "Me" -value me -variable ::share
ttk::radiobutton $f.r.b -text "Team" -value team -variable ::share
ttk::radiobutton $f.r.c -text "Public" -value all -variable ::share
pack $f.r.a $f.r.b $f.r.c -side left -padx {0 10}
ttk::label $f.l5 -text "Progress"
ttk::scale $f.sc -from 0 -to 100 -variable ::done
ttk::checkbutton $f.sync -text "Sync on Wi-Fi" -style Switch.TCheckbutton -variable ::sync
ttk::checkbutton $f.al -text "Send alerts" -variable ::alerts
grid $f.l1 $f.e1 -sticky w -pady 4
grid $f.l2 $f.c -sticky w -pady 4
grid $f.l3 $f.s -sticky w -pady 4
grid $f.l4 $f.r -sticky w -pady 4
grid $f.l5 $f.sc -sticky w -pady 4
grid x $f.sync -sticky w -pady {8 2}
grid x $f.al -sticky w -pady 2
grid configure $f.e1 $f.c $f.sc -sticky ew
grid columnconfigure $f 1 -weight 1

# A chart of the week, on a canvas.
ttk::labelframe $f.chart -text "This week" -padding 8
canvas $f.chart.c -width 220 -height 118 -highlightthickness 0
grid $f.chart -row 0 -column 2 -rowspan 7 -sticky nsew -padx {18 0}
pack $f.chart.c -fill both -expand 1
set x 12
foreach v {34 52 41 70 58 88 64} d {M T W T F S S} {
    $f.chart.c create rectangle $x [expr {100 - $v}] [expr {$x + 18}] 100 -fill #3d7bd9 -outline ""
    $f.chart.c create text [expr {$x + 9}] 112 -text $d -fill #6b7280
    incr x 29
}

# A table of the last entries.
ttk::treeview $f.t -columns {time site depth} -show headings -height 4
foreach {c t w} {time Time 90 site Site 200 depth "Depth (m)" 90} {
    $f.t heading $c -text $t -anchor w
    $f.t column $c -width $w -anchor w
}
foreach row {
    {09:12 "North pier" 4.2} {09:40 "Channel buoy 3" 11.8} {10:05 "Breakwater" 6.5}
    {10:31 "Fuel dock" 3.9} 
} { $f.t insert {} end -values $row }
$f.t selection set [lindex [$f.t children {}] 1]
grid $f.t -row 7 -column 0 -columnspan 3 -sticky nsew -pady {14 0}
grid rowconfigure $f 7 -weight 1
