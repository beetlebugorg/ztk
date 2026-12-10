# Runs the game danmaku.tcl and plays it as a person does, with key
# events. The game has no random numbers, and the script counts frames and
# not time, so each run gives the same state: the player starts in the
# field, a held key Right moves the player to the right, the patterns of
# level 1 fill the field with shots, and the player loses no life in the
# first 100 frames, which are its time of invulnerability.
# Use: ztk --headless --windowingsystem x11 --allow package,clock,event,env,exec tests/apps/danmaku.tcl SRC ?SHOTS?
# SRC is the folder of the pinned commit of danmaku.tcl.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

source [file join [file dirname [info script]] lib.tcl]
lassign $argv src app::shots
set argv {}

# Waits until the loop of the game has drawn frame n.
proc frameAt {n} {
    while {![info exists ::danmaku::state(frame)] || $::danmaku::state(frame) < $n} {
        vwait ::danmaku::state(frame)
    }
    update
}
# The place of the player on the field: the first two coordinates.
proc playerAt {} {
    lrange [.danmaku.c coords player] 0 1
}

cd $src
app::try "danmaku.tcl starts" {
    uplevel #0 {
        source danmaku-dev.tcl
        ::danmaku::main {}
    }
}
frameAt 10
app::check [winfo ismapped .danmaku.c] "the field is shown"
app::check [string equal [wm title .danmaku] danmaku.tcl] "the window has the title: [wm title .danmaku]"
lassign [playerAt] x0 y0
app::check [expr {$x0 > 0 && $y0 > 0}] "the player is in the field: $x0 $y0"
app::shot .danmaku danmaku

# A held key Right moves the player to the right, and up and down not.
focus -force .danmaku
ztk::inject .danmaku key Right press
frameAt 30
ztk::inject .danmaku key Right release
frameAt 32
lassign [playerAt] x1 y1
app::check [expr {$x1 > $x0 + 20 && $y1 == $y0}] "a held key Right moves the player right: $x0 $y0 to $x1 $y1"

# The pattern of frame 1 (a spiral) and the lines of frames 100 and 200
# put shots on the field.
frameAt 220
set shots [llength [.danmaku.c find withtag enemyShot]]
app::check [expr {$shots > 10}] "the patterns put shots on the field: $shots"
app::check [expr {$::danmaku::state(lives) <= 5 && $::danmaku::state(lives) >= 0}] "the count of lives is $::danmaku::state(lives)"
app::check [string match "Player: *" [.danmaku.if itemcget lives -text]] "the panel shows the lives: [.danmaku.if itemcget lives -text]"
app::shot .danmaku danmaku-shots
app::noErrors "danmaku.tcl"
app::done
