# A touch panel app for a screen of 800 by 480, as on a Raspberry Pi with
# a small HDMI panel and USB touch (ztk#2437). Four pages: a list that a
# finger scrolls, a form with the on-screen keyboard, a live chart, and
# a canvas to draw on. A tab bar at the bottom and a swipe on the title
# move between the pages. Each target is at least 56 pixels high, and
# nothing shows only on a hover.
#
#   ztk examples/touch-panel/main.tcl                 a window of 800 by 480
#   ztk --direct examples/touch-panel/main.tcl        the panel of a Pi
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval panel {
    variable pages {list form live draw}
    variable titles {list Trails form {Trip log} live {Trail sensor} draw Sketch}
    variable page list
    variable swipe {}
}

wm title . "Touch panel"
wm geometry . 800x480
wm minsize . 800 480
# The keyboard of the screen shows while a field has the focus, also on
# a desktop, so the example shows the same thing everywhere.
ztk::keyboard configure -mode on

set big [list [font actual TkDefaultFont -family] 18]
set huge [list [font actual TkDefaultFont -family] 22 bold]
option add *Font $big
option add *Button.padY 12
option add *Button.padX 16

# ---- the title: a swipe on it moves to the next or the last page ----
frame .top -height 64
pack .top -side top -fill x
pack propagate .top 0
label .top.title -font $huge -anchor w -padx 20
pack .top.title -side left -fill both -expand 1
label .top.hint -text "‹ swipe ›" -padx 20
pack .top.hint -side right -fill y
foreach w {.top .top.title .top.hint} {
    bindtags $w [linsert [bindtags $w] 0 Swipe]
}
bind Swipe <<TouchBegan>> {set ::panel::swipe [panel::at %W %x %y]}
bind Swipe <<TouchEnded>> {panel::swiped {*}[panel::at %W %x %y]}

# ---- the tab bar ----
frame .tabs
pack .tabs -side bottom -fill x
foreach p $::panel::pages {
    button .tabs.$p -text [dict get $::panel::titles $p] -command [list panel::show $p] \
        -relief flat -borderwidth 0 -pady 14
    grid .tabs.$p -row 0 -column [lsearch $::panel::pages $p] -sticky nsew
    grid columnconfigure .tabs [lsearch $::panel::pages $p] -weight 1 -uniform tab
}

frame .body
pack .body -side top -fill both -expand 1

# ---- the list: a drag scrolls it, and a lift lets it glide ----
frame .body.list
listbox .body.list.lb -activestyle none -borderwidth 0 -highlightthickness 0 \
    -selectmode single -exportselection 0
pack .body.list.lb -side left -fill both -expand 1
foreach t {
    "Alder Creek" "Bear Lake" "Cedar Ridge" "Deer Hollow" "Eagle Point" "Fern Gully"
    "Granite Pass" "Hawk Hill" "Iron Falls" "Juniper Flats" "Kettle Pond" "Larch Loop"
    "Maple Run" "North Fork" "Osprey Bluff" "Pine Gap" "Quail Meadow" "Raven Rock"
    "Spruce Trail" "Tamarack Bend" "Upper Basin" "Vista Knob" "Willow Bank" "Yarrow Field"
} {
    foreach n {1 2} { .body.list.lb insert end "  $t $n" }
}
# A long press marks a trail with a star: a long press is a press of
# button 3 on a touch screen.
bind .body.list.lb <Button-3> {panel::star [%W nearest %y]}

# ---- the form: the keyboard of the screen shows with the focus ----
frame .body.form -padx 24 -pady 12
label .body.form.ln -text "Name" -anchor w
entry .body.form.name -width 24
label .body.form.lt -text "Note" -anchor w
entry .body.form.note -width 24
label .body.form.ls -text "Distance, km" -anchor w
frame .body.form.km
button .body.form.km.minus -text "−" -width 3 -command {panel::km -1}
entry .body.form.km.v -textvariable ::panel::km -width 4 -justify center \
    -validate key -validatecommand {regexp {^[0-9]{0,2}$} %P}
button .body.form.km.plus -text "+" -width 3 -command {panel::km 1}
pack .body.form.km.minus .body.form.km.v .body.form.km.plus -side left -fill y
button .body.form.save -text "Save" -command panel::save
label .body.form.saved -textvariable ::panel::saved -anchor w
grid .body.form.ln .body.form.name -sticky ew -pady 6
grid .body.form.lt .body.form.note -sticky ew -pady 6
grid .body.form.ls .body.form.km -sticky w -pady 6
grid .body.form.save .body.form.saved -sticky w -pady 6
grid columnconfigure .body.form 1 -weight 1
ztk::keyboard field .body.form.name -inputtype text
ztk::keyboard field .body.form.note -inputtype text
# The number field shows the digits only.
ztk::keyboard field .body.form.km.v -inputtype number
set ::panel::km 5
set ::panel::saved ""

# ---- the live page: a chart that moves ----
frame .body.live
canvas .body.live.c -highlightthickness 0 -background white
pack .body.live.c -fill both -expand 1
set ::panel::samples {}

# ---- the drawing: each finger draws its own line ----
frame .body.draw
canvas .body.draw.c -highlightthickness 0 -background white
button .body.draw.clear -text "Clear" -command {.body.draw.c delete ink}
pack .body.draw.clear -side bottom -anchor e -padx 12 -pady 8
pack .body.draw.c -fill both -expand 1
bind .body.draw.c <<TouchBegan>> {incr ::panel::fingers; panel::ink %d %x %y new}
bind .body.draw.c <<TouchMoved>> {panel::ink %d %x %y more}
bind .body.draw.c <<TouchEnded>> {set ::panel::fingers [expr {max(0, $::panel::fingers - 1)}]}
# A mouse draws too, on a desktop. The first finger is also the pointer,
# so the mouse draws only while no finger is down.
set ::panel::fingers 0
bind .body.draw.c <ButtonPress-1> {if {!$::panel::fingers} {panel::ink m %x %y new}}
bind .body.draw.c <B1-Motion> {if {!$::panel::fingers} {panel::ink m %x %y more}}

proc panel::show {p} {
    variable page
    variable titles
    pack forget {*}[winfo children .body]
    pack .body.$p -fill both -expand 1
    set page $p
    .top.title configure -text [dict get $titles $p]
    foreach q $::panel::pages {
        .tabs.$q configure -relief [expr {$q eq $p ? "sunken" : "flat"}] \
            -font [expr {$q eq $p ? $::huge : $::big}]
    }
    if {$p ne "form"} { focus . }
}

# A swipe of more than 80 pixels to the left shows the next page, and to
# the right the last one.
proc panel::swiped {x y} {
    variable swipe
    variable pages
    variable page
    if {$swipe eq ""} return
    lassign $swipe x0 y0
    set swipe {}
    set dx [expr {$x - $x0}]
    if {abs($dx) < 80 || abs($dx) < abs($y - $y0)} return
    set i [lsearch $pages $page]
    set i [expr {$dx < 0 ? min($i + 1, [llength $pages] - 1) : max($i - 1, 0)}]
    show [lindex $pages $i]
}

# The point x y of the widget w in the window.
proc panel::at {w x y} {
    list [expr {$x + [winfo rootx $w] - [winfo rootx .]}] [expr {$y + [winfo rooty $w] - [winfo rooty .]}]
}

proc panel::star {i} {
    set t [.body.list.lb get $i]
    if {[string match "★*" $t]} {
        set t "  [string range $t 2 end]"
    } else {
        set t "★ [string trimleft $t]"
    }
    .body.list.lb delete $i
    .body.list.lb insert $i $t
}

proc panel::km {d} {
    variable km
    # The field can be empty, and `scan` reads 08 as 8.
    if {[scan $km %d n] != 1} { set n 0 }
    set km [expr {max(0, min(99, $n + $d))}]
}

proc panel::save {} {
    km 0
    set n [string trim [.body.form.name get]]
    set ::panel::saved [expr {$n eq "" ? "A name, please" : "Saved $n, $::panel::km km"}]
    focus .
}

proc panel::ink {id x y how} {
    set c .body.draw.c
    if {$how eq "new" || [$c find withtag ink$id] eq ""} {
        $c dtag ink$id ink$id
        $c create line $x $y $x $y -width 6 -capstyle round -joinstyle round \
            -fill #1e3a8a -tags [list ink ink$id]
        return
    }
    set item [lindex [$c find withtag ink$id] end]
    $c coords $item {*}[$c coords $item] $x $y
}

# The chart: a new sample each 100 ms, the last 80 samples.
proc panel::tick {} {
    variable samples
    variable page
    set t [expr {[clock milliseconds] / 1000.0}]
    lappend samples [expr {50 + 30 * sin($t) + 10 * sin($t * 3.7)}]
    if {[llength $samples] > 80} { set samples [lrange $samples end-79 end] }
    if {$page eq "live"} { draw }
    after 100 panel::tick
}

proc panel::draw {} {
    variable samples
    set c .body.live.c
    set w [winfo width $c]
    set h [winfo height $c]
    $c delete all
    if {[llength $samples] < 2} return
    set pts {}
    set step [expr {($w - 40) / 79.0}]
    set x 20
    foreach v $samples {
        lappend pts $x [expr {$h - 20 - ($h - 60) * $v / 100.0}]
        set x [expr {$x + $step}]
    }
    $c create line $pts -width 4 -fill #06694c -smooth 1 -tags chart
    $c create text 20 20 -anchor nw -text [format "%.0f %%" [lindex $samples end]] \
        -font $::huge -tags value
}

panel::show list
panel::tick
