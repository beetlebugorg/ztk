# TabBar: the tabs at the bottom of the screen, as radio buttons in the
# look of a toolbar.
oo::class create TabBar {
    constructor {w var tabs} {
        ttk::frame $w -padding {8 6 8 14}
        set i 0
        foreach t $tabs {
            ttk::radiobutton $w.t$i -text $t -value $t -variable $var -style Toolbutton
            grid $w.t$i -row 0 -column $i -sticky ew -padx 2
            grid columnconfigure $w $i -weight 1 -uniform t
            incr i
        }
    }
}
