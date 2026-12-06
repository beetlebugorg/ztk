# The sample of ttk-treeview on its reference page and in the search (tools/samples.tcl).
# size: 320x200
ttk::treeview .t -columns {size kind} -height 7 -yscrollcommand {.s set}
ttk::scrollbar .s -command {.t yview}
.t heading #0 -text Name
.t heading size -text Size
.t heading kind -text Kind
.t column #0 -width 130
.t column size -width 60 -anchor e
.t column kind -width 80
set d [.t insert {} end -text Documents -open 1 -values {{} Folder}]
.t insert $d end -text notes.txt -values {4KB Text}
.t insert $d end -text plan.pdf -values {120KB PDF}
set p [.t insert {} end -text Pictures -open 1 -values {{} Folder}]
set s [.t insert $p end -text beach.png -values {2MB Image}]
.t insert $p end -text hill.png -values {1MB Image}
.t insert {} end -text Music -values {{} Folder}
.t selection set $s
pack .s -side right -fill y -pady 10 -padx {0 10}
pack .t -side left -fill both -expand 1 -pady 10 -padx {10 0}
