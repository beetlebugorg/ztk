# The cards of the sheet: one class for each family of widgets.

oo::class create Buttons {
    superclass Card
    method fill {} {
        set f [my path]
        ttk::button $f.p -text Primary -style Primary.TButton
        ttk::button $f.d -text Default
        ttk::button $f.x -text Disabled -state disabled
        ttk::menubutton $f.m -text Menu
        grid $f.p $f.d -sticky ew -pady 3
        grid $f.x $f.m -sticky ew -pady 3
        grid configure $f.p $f.x -padx {0 3}
        grid configure $f.d $f.m -padx {3 0}
        grid columnconfigure $f {0 1} -weight 1
    }
}

oo::class create TextInput {
    superclass Card
    method fill {} {
        set f [my path]
        ttk::entry $f.e -textvariable ::sheet(text)
        ttk::combobox $f.c -textvariable ::sheet(kind) -values {Button Entry Scale} -state readonly
        ttk::spinbox $f.s -from 0 -to 99 -textvariable ::sheet(n) -width 6
        pack $f.e $f.c -fill x -pady 3
        pack $f.s -anchor w -pady 3
    }
}

oo::class create Choices {
    superclass Card
    method fill {} {
        set f [my path]
        ttk::checkbutton $f.c1 -text "Check box" -variable ::sheet(c1)
        ttk::checkbutton $f.c2 -text Unchecked -variable ::sheet(c2)
        ttk::radiobutton $f.ra -text "Option A" -value a -variable ::sheet(r)
        ttk::radiobutton $f.rb -text "Option B" -value b -variable ::sheet(r)
        ttk::checkbutton $f.s1 -text "Switch on" -style Switch.TCheckbutton -variable ::sheet(s1)
        ttk::checkbutton $f.s2 -text "Switch off" -style Switch.TCheckbutton -variable ::sheet(s2)
        grid $f.c1 $f.ra -sticky w -pady 2
        grid $f.c2 $f.rb -sticky w -pady 2
        grid $f.s1 $f.s2 -sticky w -pady {6 2}
        grid columnconfigure $f {0 1} -weight 1
    }
}

oo::class create Range {
    superclass Card
    method fill {} {
        set f [my path]
        ttk::scale $f.s -from 0 -to 100 -variable ::sheet(level)
        ttk::progressbar $f.p -value 64
        ttk::progressbar $f.q -value 30
        pack $f.s $f.p $f.q -fill x -pady 6
    }
}

oo::class create Tabs {
    superclass Card
    method fill {} {
        set f [my path]
        ttk::notebook $f.nb
        foreach {n t} {a Home b Files c Settings} {
            $f.nb add [ttk::frame $f.nb.$n -padding 8] -text $t
        }
        ttk::label $f.nb.a.l -text "A page of a notebook."
        pack $f.nb.a.l -anchor w
        pack $f.nb -fill both -expand 1
    }
}

oo::class create Tree {
    superclass Card
    method fill {} {
        set t [my path].t
        ttk::treeview $t -show tree -height 4
        $t insert {} end -id src -text src -open 1
        $t insert src end -text main.tcl
        $t insert src end -id ui -text ui.tcl
        $t insert {} end -text assets
        $t selection set ui
        pack $t -fill both -expand 1
    }
}

oo::class create Table {
    superclass Card
    method fill {} {
        set t [my path].t
        ttk::treeview $t -columns {w kind opts} -show headings -height 3
        # Columns of 120 pixels: the table asks for no more than its two
        # columns of the sheet, so the three columns stay equal.
        foreach {c title} {w Widget kind Kind opts Options} {
            $t heading $c -text $title -anchor w
            $t column $c -width 120
        }
        foreach row {{button Classic 34} {ttk::treeview Themed 21} {canvas Classic 27}} {
            $t insert {} end -values $row
        }
        $t selection set [lindex [$t children {}] 1]
        pack $t -fill both -expand 1
    }
}

oo::class create Shapes {
    superclass Card
    method fill {} {
        set c [my path].c
        canvas $c -width 200 -height 96 -highlightthickness 0
        pack $c -fill both -expand 1
        $c create oval 14 20 70 76 -fill #3d7bd9 -outline ""
        $c create rectangle 86 28 136 78 -fill #e0a030 -outline ""
        $c create polygon 150 78 176 22 202 78 -fill #3aa675 -outline ""
        $c create line 10 88 210 88 -fill #9ca3af -width 2
    }
}
