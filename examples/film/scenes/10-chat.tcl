# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 9. Talk: a chat app. A concept mock-up: it looks like an app and only
# plays a demo.

# A round avatar with initials and an optional presence dot.
proc chatAvatar {c x y r hue who {presence ""} {ring #ffffff} {tags ""}} {
    $c create oval [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}] -fill [hsv $hue 0.55 0.85] -outline "" -tags $tags
    $c create oval [expr {$x-$r+3}] [expr {$y-$r+2}] [expr {$x+$r-5}] [expr {$y+$r-6}] -fill [hsv $hue 0.45 0.92] -outline "" -tags $tags
    set ini [join [lmap w [split $who] {string index $w 0}] ""]
    $c create text $x $y -text $ini -fill white -font [list Helvetica [expr {int($r*0.6)}] bold] -tags $tags
    if {$presence ne ""} {
        set d [expr {$r * 0.32}]
        set px [expr {$x + $r*0.72}]; set py [expr {$y + $r*0.72}]
        $c create oval [expr {$px-$d-2}] [expr {$py-$d-2}] [expr {$px+$d+2}] [expr {$py+$d+2}] -fill $ring -outline "" -tags $tags
        $c create oval [expr {$px-$d}] [expr {$py-$d}] [expr {$px+$d}] [expr {$py+$d}] -fill [dict get {on #22c55e away #f59e0b off #cbd5e1} $presence] -outline "" -tags $tags
    }
}
proc chatBadge {c x y n {bg #ef4444}} {
    set w [expr {max(18, [font measure {Helvetica 8 bold} $n] + 10)}]
    rrect $c [expr {$x-$w/2}] [expr {$y-9}] [expr {$x+$w/2}] [expr {$y+9}] 9 -fill $bg -outline ""
    $c create text $x $y -text $n -fill white -font {Helvetica 8 bold}
}
proc sceneChat {} {
    set c [stage #ffffff]
    # The workspace rail.
    $c create rectangle 0 0 72 720 -fill #1e1b4b -outline ""
    foreach i {0 1 2 3} w {N K O +} hue {0.7 0.08 0.45 0} {
        set y [expr {36 + $i*62}]
        if {$w eq "+"} {
            rrect $c 16 [expr {$y-20}] 56 [expr {$y+20}] 12 -fill #2e2a63 -outline ""
            $c create text 36 $y -text + -fill #a5b4fc -font {Helvetica 18}
            continue
        }
        rrect $c 16 [expr {$y-20}] 56 [expr {$y+20}] 12 -fill [hsv $hue 0.6 0.9] -outline ""
        $c create text 36 $y -text $w -fill white -font {Helvetica 15 bold}
        if {$i == 0} { rrect $c 0 [expr {$y-14}] 6 [expr {$y+14}] 3 -fill white -outline "" }
        if {$i == 1} { chatBadge $c 54 [expr {$y-18}] 3 }
    }
    chatAvatar $c 36 680 18 0.9 "Sam Hale" on #1e1b4b
    # The conversation list.
    $c create rectangle 72 0 380 720 -fill #f8f9fc -outline ""
    $c create line 380 0 380 720 -fill #e6e8f0
    $c create text 92 34 -anchor w -text "Northbeam" -fill #111827 -font {Helvetica 16 bold}
    $c create polygon 196 31 204 31 200 37 -fill #6b7280 -outline ""
    rrect $c 330 20 362 48 8 -fill #ffffff -outline #e6e8f0
    $c create line 340 40 352 28 -fill #4b5563 -width 2
    $c create line 338 42 344 42 -fill #4b5563 -width 2
    rrect $c 88 62 364 94 10 -fill #eef0f6 -outline ""
    icon $c search 106 78 #9ca3af 0.75
    $c create text 120 78 -anchor w -text "Search" -fill #9ca3af -font {Helvetica 10}
    $c create text 320 78 -anchor w -text "Ctrl K" -fill #b6bcc8 -font {Helvetica 8}
    $c create text 92 118 -anchor w -text "CHANNELS" -fill #9ca3af -font {Helvetica 8 bold}
    set y 144
    foreach {ch n} {design "" launch 5 random ""} {
        $c create text 96 $y -anchor w -text "#" -fill #9ca3af -font {Helvetica 13 bold}
        $c create text 114 $y -anchor w -text $ch -fill [expr {$n ne "" ? "#111827" : "#4b5563"}] -font [list Helvetica 11 [expr {$n ne "" ? "bold" : "normal"}]]
        if {$n ne ""} { chatBadge $c 348 $y $n #6366f1 }
        incr y 28
    }
    $c create text 92 236 -anchor w -text "DIRECT MESSAGES" -fill #9ca3af -font {Helvetica 8 bold}
    set y 278
    foreach {who pres hue prev tm unread} {
        "Maya Chen" on 0.92 "Typing..." now ""
        "Leo Park" away 0.55 "Pushed the fix to staging" 9:41 2
        "Ines Duarte" on 0.12 "Sounds good, see you then" 9:20 ""
        "Omar Reyes" off 0.38 "You: thanks for the notes!" Tue ""
        "Design Crew" on 0.75 "Ines: new icons are up" Mon 12
        "Tara Quinn" off 0.03 "Can we move standup?" Mon ""
    } {
        if {$who eq "Maya Chen"} { rrect $c 84 [expr {$y-28}] 368 [expr {$y+28}] 10 -fill #e9e9fd -outline "" }
        chatAvatar $c 112 $y 20 $hue $who $pres [expr {$who eq "Maya Chen" ? "#e9e9fd" : "#f8f9fc"}]
        $c create text 142 [expr {$y-10}] -anchor w -text $who -fill #111827 -font {Helvetica 11 bold}
        $c create text 142 [expr {$y+10}] -anchor w -text $prev -fill [expr {$who eq "Maya Chen" ? "#6366f1" : "#6b7280"}] -font {Helvetica 9} -tags [expr {$who eq "Maya Chen" ? "chprev" : ""}]
        $c create text 358 [expr {$y-10}] -anchor e -text $tm -fill #9ca3af -font {Helvetica 8}
        if {$unread ne ""} { chatBadge $c 348 [expr {$y+10}] $unread }
        incr y 64
    }
    # The thread header; chrome is kept above the scrolling messages.
    $c create rectangle 381 0 1280 64 -fill #ffffff -outline "" -tags chrome
    $c create line 381 64 1280 64 -fill #eceef3 -tags chrome
    chatAvatar $c 418 32 18 0.92 "Maya Chen" on #ffffff chrome
    $c create text 446 24 -anchor w -text "Maya Chen" -fill #111827 -font {Helvetica 13 bold} -tags chrome
    $c create text 446 43 -anchor w -text "Active now  ·  Product design" -fill #22a35a -font {Helvetica 9} -tags chrome
    foreach x {1150 1190 1230} k {call video info} {
        rrect $c [expr {$x-16}] 16 [expr {$x+16}] 48 10 -fill #f3f4f8 -outline "" -tags chrome
        switch $k {
            call { $c create line [expr {$x-5}] 26 [expr {$x-6}] 32 [expr {$x-1}] 38 [expr {$x+6}] 39 -fill #4b5563 -width 3 -smooth 1 -capstyle round -tags chrome }
            video { $c create rectangle [expr {$x-8}] 27 [expr {$x+3}] 37 -fill #4b5563 -outline "" -tags chrome; $c create polygon [expr {$x+3}] 32 [expr {$x+9}] 27 [expr {$x+9}] 37 -fill #4b5563 -tags chrome }
            info { $c create oval [expr {$x-8}] 24 [expr {$x+8}] 40 -outline #4b5563 -width 2 -tags chrome; $c create text $x 32 -text i -fill #4b5563 -font {Helvetica 9 bold} -tags chrome }
        }
    }
    # The composer.
    $c create rectangle 381 628 1280 720 -fill #ffffff -outline "" -tags chrome
    rrect $c 404 640 1256 700 14 -fill #ffffff -outline #dfe2ea -tags {chrome chbox}
    $c create oval 418 656 446 684 -fill #f3f4f8 -outline "" -tags chrome
    $c create text 432 669 -text + -fill #4b5563 -font {Helvetica 15 bold} -tags chrome
    $c create text 460 670 -anchor w -text "Message Maya Chen" -fill #9ca3af -font {Helvetica 11} -tags {chrome chin}
    $c create line 0 0 0 0 -fill #6366f1 -width 2 -tags {chrome chcaret}
    $c create oval 1130 661 1146 677 -outline #6b7280 -width 2 -tags chrome
    $c create arc 1134 664 1142 674 -start 200 -extent 140 -style arc -outline #6b7280 -width 2 -tags chrome
    $c create line 1168 662 1168 676 -fill #6b7280 -width 2 -tags chrome
    $c create oval 1164 658 1172 666 -outline #6b7280 -width 2 -tags chrome
    $c create oval 1200 650 1240 690 -fill #c7d2fe -outline "" -tags {chrome chsend}
    $c create polygon 1212 662 1230 670 1212 678 1216 670 -fill white -outline "" -tags chrome
    # The messages so far.
    set ::chY 86; set ::chScroll 0.0; set ::chTarget 0.0; set ::chSlides {}; set ::chN 0
    $c create line 420 100 1240 100 -fill #eceef3 -tags thr
    rrect $c 786 88 874 112 12 -fill #ffffff -outline #eceef3 -tags thr
    $c create text 830 100 -text Today -fill #6b7280 -font {Helvetica 9 bold} -tags thr
    set ::chY 126
    chatMsg $c them "Morning! Did the overnight build finish?" 9:12 0
    chatMsg $c me "All green. Beta goes out today." 9:14 0
    $c itemconfigure rc1 -text "✓✓ Read" -fill #6366f1
    # The script: each event at its ms.
    set ::chEvents {
        -1  {chatMsg $c them "Amazing. Can you share the new dashboard?" 9:31}
        150 {chatType $c "Here's the first pass, still rough"}
        620 {chatSend $c "Here's the first pass, still rough"}
        780 {chatTyping $c 1}
        900 {chatRead $c}
        1240 {chatTyping $c 0 "Sent a photo"; chatImage $c 9:32}
        1400 {chatType $c "Love it. The colors are perfect"}
        1860 {chatSend $c "Love it. The colors are perfect"}
        2020 {chatReact $c}
        2050 {chatTyping $c 1}
        2200 {chatRead $c}
        2480 {chatTyping $c 0 "Let's ship it Friday!"; chatMsg $c them "Let's ship it Friday!" 9:33}
        2560 {chatType $c "Friday it is."}
        2860 {chatSend $c "Friday it is."}
    }
    chatAnim $c [clock milliseconds] 0
}
# Adds a text bubble at the bottom of the thread.
proc chatMsg {c who msg tm {slide 1}} {
    set me [expr {$who eq "me"}]
    set i [incr ::chN]
    set tg [list thr m$i]
    set y [expr {$::chY - $::chScroll}]
    set id [$c create text 0 0 -anchor nw -text $msg -font {Helvetica 12} -fill [expr {$me ? "white" : "#111827"}] -width 420 -tags $tg]
    lassign [$c bbox $id] x0 y0 x1 y1
    set w [expr {$x1 - $x0}]; set h [expr {$y1 - $y0}]
    set bx [expr {$me ? 1240 - $w - 32 : 456}]
    set b [rrect $c $bx $y [expr {$bx + $w + 32}] [expr {$y + $h + 20}] 16 -fill [expr {$me ? "#6366f1" : "#f1f2f6"}] -outline "" -tags $tg]
    # A flat corner where the bubble meets its side.
    if {$me} { $c create rectangle [expr {$bx+$w+16}] [expr {$y+$h+6}] [expr {$bx+$w+32}] [expr {$y+$h+20}] -fill #6366f1 -outline "" -tags $tg } else { $c create rectangle $bx [expr {$y+$h+6}] [expr {$bx+16}] [expr {$y+$h+20}] -fill #f1f2f6 -outline "" -tags $tg }
    $c coords $id [expr {$bx + 16}] [expr {$y + 10}]
    $c raise $id
    set ty [expr {$y + $h + 32}]
    if {$me} {
        $c create text 1240 $ty -anchor e -text "$tm   " -fill #9ca3af -font {Helvetica 8} -tags $tg
        $c create text 1240 $ty -anchor e -text "✓ Sent" -fill #9ca3af -font {Helvetica 8 bold} -tags [concat $tg rc$i]
        set ::chLastRc rc$i
    } else {
        chatAvatar $c 426 [expr {$y + $h + 6}] 14 0.92 "Maya Chen" "" #ffffff $tg
        $c create text 458 $ty -anchor w -text "Maya  $tm" -fill #9ca3af -font {Helvetica 8} -tags $tg
    }
    chatPush $c m$i [expr {$h + 56}] $slide
}
# Moves the bottom down by H, scrolls when it passes the composer, and
# slides the new item TAG up into place.
proc chatPush {c tag h slide} {
    set ::chLast $tag
    set ::chY [expr {$::chY + $h}]
    if {$::chY - $::chTarget > 616} { set ::chTarget [expr {$::chY - 616}] }
    if {$slide} { $c move $tag 0 16; lappend ::chSlides $tag 16.0 }
    $c raise chrome
}
# The image attachment card.
proc chatImage {c tm} {
    set i [incr ::chN]
    set tg [list thr m$i]
    set y [expr {$::chY - $::chScroll}]
    set x 456
    rrect $c $x $y [expr {$x+300}] [expr {$y+214}] 16 -fill #f1f2f6 -outline "" -tags [concat $tg imgcard]
    # A picture of a harbor at dusk, drawn from strips.
    for {set k 0} {$k < 120} {incr k 6} {
        $c create rectangle [expr {$x+8}] [expr {$y+8+$k}] [expr {$x+292}] [expr {$y+14+$k}] -fill [mix #f9a8d4 #fde68a [expr {$k/120.0}]] -outline "" -tags $tg
    }
    $c create oval [expr {$x+180}] [expr {$y+70}] [expr {$x+230}] [expr {$y+120}] -fill #fff7ed -outline "" -tags $tg
    $c create polygon [expr {$x+8}] [expr {$y+128}] [expr {$x+70}] [expr {$y+70}] [expr {$x+120}] [expr {$y+110}] [expr {$x+160}] [expr {$y+86}] [expr {$x+292}] [expr {$y+128}] -fill #7c3aed -outline "" -tags $tg
    $c create rectangle [expr {$x+8}] [expr {$y+118}] [expr {$x+292}] [expr {$y+156}] -fill #4c1d95 -outline "" -tags $tg
    foreach k {0 1 2 3} { $c create line [expr {$x+170+$k*8}] [expr {$y+126+$k*7}] [expr {$x+240-$k*8}] [expr {$y+126+$k*7}] -fill #fcd34d -width 2 -tags $tg }
    $c create text [expr {$x+16}] [expr {$y+174}] -anchor w -text "offsite-moodboard.png" -fill #111827 -font {Helvetica 10 bold} -tags $tg
    $c create text [expr {$x+16}] [expr {$y+194}] -anchor w -text "PNG  ·  2.4 MB" -fill #6b7280 -font {Helvetica 9} -tags $tg
    rrect $c [expr {$x+252}] [expr {$y+168}] [expr {$x+284}] [expr {$y+200}] 8 -fill #ffffff -outline "" -tags $tg
    $c create line [expr {$x+268}] [expr {$y+174}] [expr {$x+268}] [expr {$y+190}] -fill #4b5563 -width 2 -arrow last -arrowshape {6 6 3} -tags $tg
    $c create line [expr {$x+260}] [expr {$y+194}] [expr {$x+276}] [expr {$y+194}] -fill #4b5563 -width 2 -tags $tg
    chatAvatar $c 426 [expr {$y + 200}] 14 0.92 "Maya Chen" "" #ffffff $tg
    $c create text 458 [expr {$y + 228}] -anchor w -text "Maya  $tm" -fill #9ca3af -font {Helvetica 8} -tags $tg
    set ::chImgY $y; set ::chImgTag m$i
    chatPush $c m$i 252 1
}
# A heart reaction pops under the image card.
proc chatReact {c} {
    lassign [$c bbox imgcard] x0 y0 x1 y1
    set y [expr {$y1 - 2}]
    set tg [list thr react]
    rrect $c 600 [expr {$y-12}] 652 [expr {$y+12}] 12 -fill #eef2ff -outline #a5b4fc -tags $tg
    icon $c heart 616 $y #ef4444 0.65
    $c create text 638 $y -text 2 -fill #4338ca -font {Helvetica 9 bold} -tags $tg
    $c addtag react enclosed 604 [expr {$y-10}] 628 [expr {$y+10}]
    $c addtag thr withtag react
    set ::chPop 0
}
# Shows or hides the three-dot typing bubble.
proc chatTyping {c on {prev "Typing..."}} {
    $c delete typing
    $c itemconfigure chprev -text $prev
    if {!$on} return
    set y [expr {$::chY - $::chScroll}]
    rrect $c 456 $y 520 [expr {$y+36}] 18 -fill #f1f2f6 -outline "" -tags {thr typing}
    chatAvatar $c 426 [expr {$y + 24}] 14 0.92 "Maya Chen" "" #ffffff {thr typing}
    foreach k {0 1 2} { $c create oval 0 0 0 0 -fill #9ca3af -outline "" -tags [list thr typing tdot$k] }
    set ::chTypY $y
    if {$y + 50 > 616} { set ::chTarget [expr {$::chTarget + $y + 50 - 616}] }
    $c raise chrome
}
# Text appears in the composer, a few letters a frame.
proc chatType {c msg} { set ::chDraft $msg; set ::chDraftT [clock milliseconds] }
proc chatSend {c msg} {
    set ::chDraft ""
    $c itemconfigure chin -text "Message Maya Chen" -fill #9ca3af
    $c coords chcaret 0 0 0 0
    $c itemconfigure chsend -fill #c7d2fe
    chatMsg $c me $msg [expr {$::chN < 5 ? "9:31" : ($::chN < 7 ? "9:32" : "9:33")}]
}
proc chatRead {c} { $c itemconfigure $::chLastRc -text "✓✓ Read" -fill #6366f1 }
proc chatAnim {c t0 n} {
    set t [expr {[clock milliseconds] - $t0}]
    while {[llength $::chEvents] && [lindex $::chEvents 0] <= $t} {
        eval [lindex $::chEvents 1]
        set ::chEvents [lrange $::chEvents 2 end]
    }
    # The scroll eases toward its target.
    set d [expr {($::chTarget - $::chScroll) * 0.22}]
    if {abs($d) > 0.3} { $c move thr 0 [expr {-$d}]; set ::chScroll [expr {$::chScroll + $d}]; if {[info exists ::chTypY]} { set ::chTypY [expr {$::chTypY - $d}] } }
    # New items slide up into place.
    set s {}
    foreach {tag r} $::chSlides {
        set m [expr {$r * 0.3}]
        if {$r < 0.5} { $c move $tag 0 [expr {-$r}]; continue }
        $c move $tag 0 [expr {-$m}]
        lappend s $tag [expr {$r - $m}]
    }
    set ::chSlides $s
    # The typing dots bounce.
    if {[llength [$c find withtag tdot0]]} {
        foreach k {0 1 2} {
            set x [expr {474 + $k*14}]
            set y [expr {$::chTypY + 18 - 4 * max(0, sin($t * 0.012 - $k * 0.9))}]
            $c coords tdot$k [expr {$x-4}] [expr {$y-4}] [expr {$x+4}] [expr {$y+4}]
            $c itemconfigure tdot$k -fill [expr {$y < $::chTypY + 16 ? "#6b7280" : "#b6bcc8"}]
        }
    }
    # The draft types into the composer.
    if {[info exists ::chDraft] && $::chDraft ne ""} {
        set k [expr {min([string length $::chDraft], int(([clock milliseconds] - $::chDraftT) / 11))}]
        $c itemconfigure chin -text [string range $::chDraft 0 [expr {$k-1}]] -fill #111827
        lassign [$c bbox chin] bx0 by0 bx1 by1
        $c coords chcaret [expr {$bx1+2}] 660 [expr {$bx1+2}] 680
        $c itemconfigure chcaret -state [expr {($t / 260) % 2 ? "hidden" : "normal"}]
        $c itemconfigure chsend -fill #6366f1
    }
    # The reaction pops with a small overshoot.
    if {[info exists ::chPop] && $::chPop < 12} {
        incr ::chPop
        set g0 [expr {1 + 0.3 * sin(($::chPop - 1) / 12.0 * 3.14159)}]
        set g [expr {1 + 0.3 * sin($::chPop / 12.0 * 3.14159)}]
        lassign [$c bbox react] x0 y0 x1 y1
        $c scale react [expr {($x0+$x1)/2.0}] [expr {($y0+$y1)/2.0}] [expr {$g / $g0}] [expr {$g / $g0}]
    }
    later 16 [list chatAnim $c $t0 [incr n]]
}
