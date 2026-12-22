# The checks of tests/touch-panel.sh: the app of examples/touch-panel in
# ztk --headless at 800 by 480, with fingers from ztk::inject.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set fails 0
proc check {name got want} {
    if {$got eq $want} { puts "ok: $name"; return }
    puts "FAIL: $name: got [list $got], want [list $want]"
    incr ::fails
}
proc pause {ms} { after $ms {set ::p 1}; vwait ::p; update }
# The center of a widget in the window.
proc mid {w} {
    list [expr {[winfo rootx $w] - [winfo rootx .] + [winfo width $w] / 2}] \
        [expr {[winfo rooty $w] - [winfo rooty .] + [winfo height $w] / 2}]
}
proc tap {x y} {
    ztk::inject . touch down 1 $x $y; update; pause 30
    ztk::inject . touch up 1 $x $y; update; pause 30
}
proc drag {id x0 y0 x1 y1 {steps 6} {ms 16}} {
    ztk::inject . touch down $id $x0 $y0; update
    for {set i 1} {$i <= $steps} {incr i} {
        ztk::inject . touch move $id [expr {$x0 + ($x1 - $x0) * $i / $steps}] [expr {$y0 + ($y1 - $y0) * $i / $steps}]
        update; pause $ms
    }
    # The scroll of a list at the lift, before the glide.
    set ::atlift [lindex [.body.list.lb yview] 0]
    ztk::inject . touch up $id $x1 $y1; update
}

source [lindex $argv 0]
update
check "the window is 800 by 480" [list [winfo width .] [winfo height .]] {800 480}

# Each target is at least 56 pixels high.
set small {}
foreach w [list {*}[winfo children .tabs] .body.form.save .body.form.km.plus .body.draw.clear] {
    if {[winfo reqheight $w] < 56} { lappend small "$w [winfo reqheight $w]" }
}
check "the targets are at least 56 pixels high" $small {}

# A drag scrolls the list, and the list glides on after the lift.
lassign [mid .body.list.lb] lx ly
set y0 [lindex [.body.list.lb yview] 0]
drag 1 $lx [expr {$ly + 120}] $lx [expr {$ly - 120}] 6 12
set y1 $::atlift
pause 300
set y2 [lindex [.body.list.lb yview] 0]
check "a drag scrolls the list" [expr {$y1 > $y0}] 1
check "the list glides after the lift" [expr {$y2 > $y1}] 1
check "a drag selects no row" [.body.list.lb curselection] {}

# A long press marks the row under the finger with a star.
pause 1500
.body.list.lb yview moveto 0; update
lassign [.body.list.lb bbox 2] bx by bw bh
set px [expr {$bx + 40 + [winfo rootx .body.list.lb] - [winfo rootx .]}]
set py [expr {$by + $bh / 2 + [winfo rooty .body.list.lb] - [winfo rooty .]}]
ztk::inject . touch down 1 $px $py; update; pause 700
ztk::inject . touch up 1 $px $py; update
check "a long press stars the row" [string match "★*" [.body.list.lb get 2]] 1

# A swipe to the left on the title shows the next page, to the right the last.
lassign [mid .top.title] tx ty
drag 1 [expr {$tx + 150}] $ty [expr {$tx - 150}] $ty
check "a swipe to the left shows the form" $::panel::page form
drag 1 [expr {$tx - 150}] $ty [expr {$tx + 150}] $ty
check "a swipe to the right shows the list" $::panel::page list

# A tap on a tab shows its page; a tap on a field shows the keyboard.
tap {*}[mid .tabs.form]
check "a tap on a tab shows the form" $::panel::page form
tap {*}[mid .body.form.name]
pause 100
check "a tap on a field shows the keyboard" [dict get [ztk::keyboard state] visible] 1
ztk::inject . text "Ada"; update
check "the typed text goes to the field" [.body.form.name get] Ada
tap {*}[mid .body.form.km.plus]
tap {*}[mid .body.form.save]
check "save" $::panel::saved "Saved Ada, 6 km"
pause 100
check "the keyboard hides after save" [dict get [ztk::keyboard state] visible] 0

# The number field shows the digits, and takes two digits only.
tap {*}[mid .body.form.name]
pause 100
check "a text field shows the letters" [dict get [ztk::keyboard state] page] letters
tap {*}[mid .body.form.km.v]
pause 100
check "a number field shows the digits" [dict get [ztk::keyboard state] page] digits
.body.form.km.v delete 0 end
foreach c {x 4 2 7} { ztk::inject . text $c; update }
check "the number field takes two digits" [.body.form.km.v get] 42
tap {*}[mid .body.form.km.plus]
check "the button counts from the typed number" $::panel::km 43
.body.form.km.v delete 0 end
tap {*}[mid .body.form.save]
check "an empty number saves as 0" $::panel::saved "Saved Ada, 0 km"
pause 100

# The live page draws a chart that moves.
tap {*}[mid .tabs.live]
pause 300
set a [.body.live.c coords chart]
pause 300
set b [.body.live.c coords chart]
check "the chart draws" [expr {[llength $a] > 4}] 1
check "the chart moves" [expr {$a ne $b}] 1

# Two fingers draw two lines on the canvas.
tap {*}[mid .tabs.draw]
lassign [mid .body.draw.c] cx cy
ztk::inject . touch down 1 [expr {$cx - 200}] $cy; update
ztk::inject . touch down 2 [expr {$cx + 100}] $cy; update
for {set i 1} {$i <= 5} {incr i} {
    ztk::inject . touch move 1 [expr {$cx - 200 + $i * 20}] [expr {$cy - $i * 10}]
    ztk::inject . touch move 2 [expr {$cx + 100 + $i * 20}] [expr {$cy + $i * 10}]
    update; pause 16
}
ztk::inject . touch up 1 [expr {$cx - 100}] [expr {$cy - 50}]
ztk::inject . touch up 2 [expr {$cx + 200}] [expr {$cy + 50}]
update
check "two fingers draw two lines" [llength [.body.draw.c find withtag ink]] 2
tap {*}[mid .body.draw.clear]
check "clear" [llength [.body.draw.c find withtag ink]] 0

if {[llength $argv] > 1} {
    foreach pg {list form live draw} {
        panel::show $pg
        if {$pg eq "form"} { focus .body.form.name }
        if {$pg eq "draw"} {
            foreach {id pts} {a {120 120 220 80 320 140 420 90} b {460 260 540 180 640 240 700 160}} {
                panel::ink $id {*}[lrange $pts 0 1] new
                foreach {x y} [lrange $pts 2 end] { panel::ink $id $x $y more }
            }
        }
        update; pause 200
        image create photo shot -data [ztk::snapshot .]
        shot write [file join [lindex $argv 1] touch-panel-$pg.png] -format png
        image delete shot
    }
}
puts "[expr {$fails ? "FAIL" : "PASS"}]: $fails failures"
exit [expr {$fails > 0}]
