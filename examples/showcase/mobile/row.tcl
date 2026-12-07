# TrailRow: one row of the list: a colored dot, the name, the
# distance and the time, and a disclosure arrow.
oo::class create TrailRow {
    constructor {w name detail color} {
        ttk::frame $w -padding {14 10}
        ttk::label $w.mark -text "\u25cf" -foreground $color -font {TkDefaultFont 30}
        ttk::label $w.name -text $name -font {TkDefaultFont 16 bold}
        ttk::label $w.detail -text $detail
        ttk::label $w.go -text "›" -font {TkDefaultFont 22}
        grid $w.mark -row 0 -column 0 -rowspan 2 -padx {0 12}
        grid $w.name -row 0 -column 1 -sticky w
        grid $w.detail -row 1 -column 1 -sticky w
        grid $w.go -row 0 -column 2 -rowspan 2 -sticky e
        grid columnconfigure $w 1 -weight 1
        if {[llength [info commands ::ztk::class]]} { ::ztk::class $w.detail add muted }
    }
}
