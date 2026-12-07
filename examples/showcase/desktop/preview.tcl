# Preview: the header of a message, and its body in a read-only text.
oo::class create Preview {
    variable w
    constructor {path} {
        set w $path
        ttk::frame $w -padding {14 10}
        ttk::label $w.subject -font {TkHeadingFont 15 bold}
        ttk::label $w.from
        ttk::separator $w.sep
        text $w.body -wrap word -height 6 -borderwidth 0 -highlightthickness 0 -font TkDefaultFont
        pack $w.subject $w.from -anchor w
        pack $w.sep -fill x -pady 8
        pack $w.body -fill both -expand 1
    }
    method show {m} {
        lassign $m from subject date body
        $w.subject configure -text $subject
        $w.from configure -text "$from · $date"
        $w.body configure -state normal
        $w.body delete 1.0 end
        $w.body insert end $body
        $w.body configure -state disabled
    }
}
