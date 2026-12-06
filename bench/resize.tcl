# The window of the resize benchmark (tools/resize-frame.tcl).
# `resizeBench MODE N` makes about N managed widgets with MODE grid,
# pack, or flex (when the program has the command `flex`): rows of a
# toolbar, a column of links, and a grid of cards that wraps with flex. The page, the main row, and
# the content column nest the cards three levels deep. Each card is a
# frame with two labels. It gives the count of managed widgets.
proc resizeBench {mode n} {
    set rows [expr {max(1, $n / 55)}]
    set links [expr {max(1, $n / 10)}]
    set cards [expr {max(1, $n * 7 / 30)}]
    set count 0
    frame .page
    pack .page -fill both -expand 1
    frame .page.bars
    frame .page.main
    frame .page.main.nav
    frame .page.main.content
    frame .page.main.content.cards
    if {$mode eq "flex"} {
        flex container .page -direction column
        flex .page.bars
        flex .page.main -grow 1
        flex container .page.bars -direction column
        flex .page.main.nav -shrink 0 -basis 120
        flex container .page.main.nav -direction column -gap 2
        flex .page.main.content -grow 1 -basis 0
        flex container .page.main.content -direction column -padding 8
        flex .page.main.content.cards -grow 1
        flex container .page.main.content.cards -wrap wrap -gap 8 -aligncontent start
    } elseif {$mode eq "pack"} {
        pack .page.bars -side top -fill x
        pack .page.main -side top -fill both -expand 1
        pack .page.main.nav -side left -fill y
        pack .page.main.content -side left -fill both -expand 1
        pack .page.main.content.cards -fill both -expand 1 -padx 8 -pady 8
    } else {
        grid .page.bars -sticky ew
        grid .page.main -sticky nsew
        grid rowconfigure .page 1 -weight 1
        grid columnconfigure .page 0 -weight 1
        grid .page.main.nav .page.main.content -sticky nsew
        grid columnconfigure .page.main 1 -weight 1
        grid rowconfigure .page.main 0 -weight 1
        grid .page.main.content.cards -sticky nsew -padx 8 -pady 8
        grid columnconfigure .page.main.content 0 -weight 1
        grid rowconfigure .page.main.content 0 -weight 1
    }
    incr count 6
    for {set r 0} {$r < $rows} {incr r} {
        set row .page.bars.r$r
        frame $row
        for {set c 0} {$c < 8} {incr c} { label $row.b$c -text "Tool $c" }
        frame $row.space
        label $row.find -text "Find"
        if {$mode eq "flex"} {
            flex $row
            flex container $row -gap 4 -align center -padding 2
            flex {*}[lrange [winfo children $row] 0 7] -shrink 0
            flex $row.space -grow 1
            flex $row.find -basis 80
        } elseif {$mode eq "pack"} {
            pack $row -fill x
            pack {*}[lrange [winfo children $row] 0 7] -side left -padx 2 -pady 2
            pack $row.find -side right -padx 2 -pady 2
            pack $row.space -side left -fill x -expand 1
        } else {
            grid $row -sticky ew
            grid {*}[lrange [winfo children $row] 0 7] $row.space $row.find -padx 2 -pady 2
            grid columnconfigure $row 8 -weight 1
        }
        incr count 11
    }
    for {set i 0} {$i < $links} {incr i} {
        label .page.main.nav.l$i -text "Link $i" -anchor w
        if {$mode eq "flex"} {
            flex .page.main.nav.l$i
        } elseif {$mode eq "pack"} {
            pack .page.main.nav.l$i -fill x
        } else {
            grid .page.main.nav.l$i -sticky ew
        }
        incr count
    }
    for {set i 0} {$i < $cards} {incr i} {
        set c .page.main.content.cards.c$i
        # pack has no wrap: a row frame for each 6 cards, made before its cards.
        set line .page.main.content.cards.r[expr {$i / 6}]
        if {$mode eq "pack" && $i % 6 == 0} { frame $line; pack $line -fill x; incr count }
        frame $c -borderwidth 1 -relief solid
        label $c.t -text "Card $i"
        label $c.s -text "Some text"
        if {$mode eq "flex"} {
            flex $c -basis 140 -grow 1
            flex container $c -direction column -padding 6
            flex $c.t $c.s
        } elseif {$mode eq "pack"} {
            pack $c -in $line -side left -fill both -expand 1 -padx 4 -pady 4
            pack $c.t $c.s -anchor w
        } else {
            grid $c -row [expr {$i / 6}] -column [expr {$i % 6}] -sticky nsew -padx 4 -pady 4
            grid $c.t -sticky w
            grid $c.s -sticky w
        }
        incr count 3
    }
    if {$mode eq "grid"} {
        for {set k 0} {$k < 6} {incr k} { grid columnconfigure .page.main.content.cards $k -weight 1 -uniform c }
    }
    return $count
}
