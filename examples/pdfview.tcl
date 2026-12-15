# A PDF viewer on ztk::pdfview: the name of the file, a page field with
# the page count, previous and next, zoom out, zoom in, fit width, and
# fit page. With a file name after the script it opens that file with
# ztcl::pdf open; with none it makes a sample document of six pages.
#
#   ztk --allow file examples/pdfview.tcl manual.pdf
#
# Keys: Left and Right go to the previous and the next page, Control-plus
# and Control-minus zoom, Control-0 fits the width, and the keys of the
# view scroll (Up, Down, Page Up, Page Down, Home, End).
# ztk only: it uses ztk::pdfview. tests/shots.sh does not run it in wish.

package require ztcl::pdf
wm title . "PDF viewer"

# A sample document: on each page a band of color, lines of "text", and
# a row of squares that counts the page.
proc sample {} {
    set d [ztcl::pdf create]
    set colors {{0.15 0.39 0.92} {0.96 0.62 0.04} {0.06 0.73 0.51} {0.86 0.15 0.15} {0.49 0.23 0.93} {0.4 0.4 0.4}}
    for {set i 1} {$i <= 6} {incr i} {
        set p [ztcl::pdf page $d 420 594]
        ztcl::pdf rect $d $p 36 500 348 58 -fill [lindex $colors [expr {$i - 1}]]
        for {set y 450} {$y > 120} {incr y -24} {
            ztcl::pdf rect $d $p 36 $y [expr {220 + ($y * 7) % 128}] 10 -fill {0.7 0.7 0.7}
        }
        for {set k 0} {$k < $i} {incr k} {
            ztcl::pdf rect $d $p [expr {36 + 22 * $k}] 48 14 14 -fill {0.2 0.2 0.2}
        }
    }
    return $d
}

set file [lindex $argv 0]
if {$file ne ""} {
    set f [open $file rb]
    set doc [ztcl::pdf open [read $f]]
    close $f
    set name [file tail $file]
} else {
    set doc [sample]
    set name "Sample document"
}

ttk::frame .bar -padding 4
ttk::label .bar.name -text $name
ttk::button .bar.prev -text "Previous" -command {go -1}
ttk::entry .bar.page -width 4 -justify right -textvariable pageField
ttk::label .bar.count
ttk::button .bar.next -text "Next" -command {go 1}
ttk::button .bar.out -text "-" -width 2 -command {zoom 0.8}
ttk::label .bar.zoom -width 6 -anchor center
ttk::button .bar.in -text "+" -width 2 -command {zoom 1.25}
ttk::button .bar.width -text "Fit width" -command {fit fitwidth}
ttk::button .bar.fitpage -text "Fit page" -command {fit fitpage}
pack .bar.name -side left -padx {4 12}
pack .bar.prev .bar.page .bar.count .bar.next -side left -padx 2
pack .bar.fitpage .bar.width .bar.in .bar.zoom .bar.out -side right -padx 2
pack .bar -fill x

# The page changed: the field, the count, and the buttons.
proc shown {n} {
    set ::pageField $n
    .bar.count configure -text "of [.v pages]"
    .bar.prev state [expr {$n > 1 ? "!disabled" : "disabled"}]
    .bar.next state [expr {$n < [.v pages] ? "!disabled" : "disabled"}]
    showZoom
}

proc showZoom {} {
    .bar.zoom configure -text "[expr {round([.v scale] * 100)}]%"
}

proc go {step} {
    set n [expr {[.v page] + $step}]
    if {$n >= 1 && $n <= [.v pages]} { .v page $n }
}

# The zoom as a percent, from the pixels of a point, times FACTOR.
proc zoom {factor} {
    set z [expr {round([.v scale] * 100 * $factor)}]
    .v configure -zoom [expr {max(10, min(6400, $z))}]
    showZoom
}

proc fit {how} {
    .v configure -zoom $how
    update idletasks
    showZoom
}

ztk::pdfview .v -document $doc -width 480 -height 560 -pagecommand shown
pack .v -fill both -expand 1

# Enter in the field goes to its page.
bind .bar.page <Return> {
    if {[string is integer -strict $pageField] && $pageField >= 1 && $pageField <= [.v pages]} {
        .v page $pageField
    } else {
        set pageField [.v page]
    }
}
bind . <Left> {if {[focus] ne ".bar.page"} {go -1}}
bind . <Right> {if {[focus] ne ".bar.page"} {go 1}}
bind . <Control-plus> {zoom 1.25}
bind . <Control-equal> {zoom 1.25}
bind . <Control-minus> {zoom 0.8}
bind . <Control-0> {fit fitwidth}

update idletasks
shown [.v page]
focus .v
