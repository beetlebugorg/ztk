# Card: a labeled frame in the grid of the sheet. A subclass fills it.
oo::class create Card {
    variable w
    constructor {path title row col args} {
        set w $path
        ttk::labelframe $w -text $title -padding 10
        grid $w -in .sheet -row $row -column $col -sticky nsew -padx 6 -pady 6 {*}$args
        my fill
    }
    method fill {} {}
    method path {} { return $w }
}
