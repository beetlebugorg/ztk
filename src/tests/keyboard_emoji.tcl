# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the emoji picker of the on-screen keyboard (src/osk/emoji.zig,
# ztk#2430) in ztk --headless: the emoji key opens it, a tap types an
# emoji in a focused entry as one commit and puts it in the recent list,
# a tab and the wheel and a drag scroll the grid, a long press types a
# skin tone, the search view finds an emoji by its CLDR name, and ABC
# goes back to the letters. It prints one line for each failed check,
# and its result is 1 when a check fails (src/tests/keyboard.zig).
set ::failed 0
proc ok {name cond} { if {![uplevel 1 [list expr $cond]]} { puts "FAIL: $name"; set ::failed 1 } }
wm geometry . 800x480
entry .e
pack .e -side top -fill x
ztk::keyboard configure -mode on
ztk::keyboard language en-US
focus -force .e
update

proc tap {x y} {
    ztk::inject . touch down 1 $x $y
    ztk::inject . touch up 1 $x $y
    update
}
proc center {k} { lassign $k text x y w h; list [expr {$x + $w/2}] [expr {$y + $h/2}] }
proc state {key} { dict get [ztk::keyboard emoji state] $key }
proc key {name} {
    foreach k [ztk::keyboard emoji keys] { if {[lindex $k 0] eq $name} { return [center $k] } }
    error "no key $name"
}

# The emoji key of the letters opens the picker.
foreach k [ztk::keyboard keys] {
    if {[lindex $k 0] eq "emoji"} { lassign $k - - x y w h; tap [expr {$x + $w/2}] [expr {$y + $h/2}] }
}
ok opens {[state open] == 1}
ok groups {[llength [ztk::keyboard emoji groups]] == 9}

# A tap on the first cell types it.
set first [lindex [ztk::keyboard emoji cells] 0]
tap {*}[center $first]
ok type-first {[.e get] eq [lindex $first 0]}
ok recent {[state recent] eq [list [lindex $first 0]]}

# The tab of Flags scrolls to the flags.
tap {*}[key tab9]
ok tab-scroll {[state scroll] > 0}
ok tab-flags {[lindex [ztk::keyboard emoji cells] 0 0] eq "\U1F3C1"}
tap {*}[key tab0]
ok tab-recent {[state scroll] == 0}

# The wheel and a drag scroll the grid.
lassign [center $first] cx cy
ztk::inject . wheel $cx $cy -240
update
ok wheel {[state scroll] == 88}
ztk::inject . touch down 1 $cx [expr {$cy + 40}]
ztk::inject . touch move 1 $cx $cy
ztk::inject . touch up 1 $cx $cy
update
ok drag {[state scroll] == 128}
ok drag-types-no-emoji {[.e get] eq [lindex $first 0]}

# A long press on the waving hand and a release on its third tone.
tap {*}[key tab2]
.e delete 0 end
set hand {}
foreach c [ztk::keyboard emoji cells] { if {[lindex $c 0] eq "\U1F44B"} { set hand $c } }
ok hand-shows {$hand ne ""}
lassign [center $hand] hx hy
ztk::inject . touch down 1 $hx $hy
ztk::clock set [expr {[ztk::clock get] + 600}]
ztk::inject . touch move 1 $hx [expr {$hy - 1}]
update
set tones [ztk::keyboard emoji tones]
ok tones-show {[llength $tones] == 6}
ztk::inject . touch up 1 {*}[center [lindex $tones 3]]
update
ok tone {[.e get] eq "\U1F44B\U1F3FD"}
ok tone-recent {[lindex [state recent] 0] eq "\U1F44B\U1F3FD"}

# The search view types into its field, and a result types the emoji.
.e delete 0 end
tap {*}[key search]
ok searching {[state search] == 1}
foreach c {r e d space h e a r t} { tap {*}[key $c] }
ok query {[state query] eq "red heart"}
ok entry-untouched {[.e get] eq ""}
set res [ztk::keyboard emoji cells]
ok result {[lindex $res 0 0] eq "❤️"}
tap {*}[center [lindex $res 0]]
ok result-types {[.e get] eq "❤️"}
ok search-cmd {"\U1F1E9\U1F1EA" in [ztk::keyboard emoji search germany]}
tap {*}[key back]
ok back {[state search] == 0}

# ABC goes back to the letters, and the keys type letters again.
tap {*}[key abc]
ok closed {[state open] == 0}
.e delete 0 end
foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "q"} { lassign $k - - x y w h; tap [expr {$x + $w/2}] [expr {$y + $h/2}] } }
ok letters {[.e get] eq "q"}

set ::failed
