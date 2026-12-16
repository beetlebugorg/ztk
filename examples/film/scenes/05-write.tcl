# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 5. Write: a word processor. A concept mock-up: it looks like an app and only
# plays a demo.

# A small toolbar glyph drawn on the chrome canvas.
proc writeGlyph {c kind x y {col #3c4350}} {
    switch $kind {
        paste { $c create rectangle [expr {$x-9}] [expr {$y-10}] [expr {$x+9}] [expr {$y+12}] -outline $col -width 2; $c create rectangle [expr {$x-4}] [expr {$y-13}] [expr {$x+4}] [expr {$y-7}] -fill $col -outline "" }
        cut   { $c create oval [expr {$x-8}] [expr {$y+3}] [expr {$x-2}] [expr {$y+9}] -outline $col -width 2; $c create oval [expr {$x+2}] [expr {$y+3}] [expr {$x+8}] [expr {$y+9}] -outline $col -width 2; $c create line [expr {$x-3}] [expr {$y+3}] [expr {$x+5}] [expr {$y-9}] -fill $col -width 2; $c create line [expr {$x+3}] [expr {$y+3}] [expr {$x-5}] [expr {$y-9}] -fill $col -width 2 }
        copy  { $c create rectangle [expr {$x-7}] [expr {$y-9}] [expr {$x+4}] [expr {$y+4}] -outline $col -width 2; $c create rectangle [expr {$x-3}] [expr {$y-5}] [expr {$x+8}] [expr {$y+9}] -outline $col -width 2 -fill #f7f8fa }
        left - center - right - justify {
            foreach dy {-6 -2 2 6} w {14 9 14 9} {
                if {$kind eq "justify"} { set w 14 }
                switch $kind { left { set x0 [expr {$x-7}] } center { set x0 [expr {$x-$w/2.0}] } right { set x0 [expr {$x+7-$w}] } justify { set x0 [expr {$x-7}] } }
                $c create line $x0 [expr {$y+$dy}] [expr {$x0+$w}] [expr {$y+$dy}] -fill $col -width 2
            }
        }
        bullets { foreach dy {-5 0 5} { $c create oval [expr {$x-8}] [expr {$y+$dy-1.5}] [expr {$x-5}] [expr {$y+$dy+1.5}] -fill $col -outline ""; $c create line [expr {$x-2}] [expr {$y+$dy}] [expr {$x+8}] [expr {$y+$dy}] -fill $col -width 2 } }
        numbers { foreach dy {-5 0 5} k {1 2 3} { $c create text [expr {$x-6}] [expr {$y+$dy}] -text $k -fill $col -font {Helvetica 6 bold}; $c create line [expr {$x-2}] [expr {$y+$dy}] [expr {$x+8}] [expr {$y+$dy}] -fill $col -width 2 } }
        image { $c create rectangle [expr {$x-9}] [expr {$y-7}] [expr {$x+9}] [expr {$y+7}] -outline $col -width 2; $c create polygon [expr {$x-7}] [expr {$y+5}] [expr {$x-2}] [expr {$y-1}] [expr {$x+2}] [expr {$y+3}] [expr {$x+4}] [expr {$y+1}] [expr {$x+7}] [expr {$y+5}] -fill $col; $c create oval [expr {$x+2}] [expr {$y-5}] [expr {$x+5}] [expr {$y-2}] -fill $col -outline "" }
        table { $c create rectangle [expr {$x-9}] [expr {$y-8}] [expr {$x+9}] [expr {$y+8}] -outline $col -width 2; $c create line [expr {$x-9}] [expr {$y-2}] [expr {$x+9}] [expr {$y-2}] -fill $col; $c create line [expr {$x-9}] [expr {$y+3}] [expr {$x+9}] [expr {$y+3}] -fill $col; $c create line $x [expr {$y-8}] $x [expr {$y+8}] -fill $col }
        comment { rrect $c [expr {$x-9}] [expr {$y-8}] [expr {$x+9}] [expr {$y+5}] 3 -fill "" -outline $col -width 2; $c create polygon [expr {$x-4}] [expr {$y+5}] [expr {$x-4}] [expr {$y+10}] [expr {$x+1}] [expr {$y+5}] -fill $col }
    }
}
proc sceneWrite {} {
    clear
    frame .w -background #eef1f5
    place .w -x 1280 -y 0 -width 1280 -height 720
    set ::cur .w
    set c [canvas .w.cv -width 1280 -height 720 -background #e9ecf1 -highlightthickness 0 -borderwidth 0]
    place $c -x 0 -y 0
    set ui {Helvetica 10}
    # The title bar.
    vgrad $c 0 0 1280 36 #2f5fb3 #284f99 6
    foreach x {18 38 58} col {#ff5f57 #febc2e #28c840} { $c create oval [expr {$x-6}] 12 [expr {$x+6}] 24 -fill $col -outline "" }
    $c create text 640 18 -text "The Lamplighter.qdoc  •  Saved to Cloud Shelf" -fill #ffffff -font {Helvetica 11 bold}
    rrect $c 960 8 1170 28 10 -fill #4673c2 -outline ""
    icon $c search 976 18 #dfe8f7 0.7
    $c create text 990 18 -anchor w -text "Search in document" -fill #c8d6ee -font $ui
    rrect $c 1184 8 1250 28 10 -fill #ffffff -outline ""
    $c create text 1217 18 -text "Share" -fill #2b579a -font {Helvetica 10 bold}
    $c create oval 1256 8 1276 28 -fill #f59e0b -outline ""
    $c create text 1266 18 -text M -fill white -font {Helvetica 9 bold}
    # The ribbon tabs.
    $c create rectangle 0 36 1280 64 -fill #284f99 -outline ""
    set x 20
    foreach t {File Home Insert Design Layout References Review View} {
        set w [expr {[font measure {Helvetica 11} $t] + 26}]
        if {$t eq "Home"} {
            $c create rectangle $x 40 [expr {$x+$w}] 64 -fill #f7f8fa -outline ""
            $c create text [expr {$x+$w/2}] 52 -text $t -fill #2b579a -font {Helvetica 11 bold}
        } else {
            $c create text [expr {$x+$w/2}] 52 -text $t -fill #e6edf9 -font {Helvetica 11}
        }
        incr x $w
    }
    # The ribbon body.
    $c create rectangle 0 64 1280 138 -fill #f7f8fa -outline ""
    $c create line 0 138 1280 138 -fill #d4d9e1
    writeGlyph $c paste 34 92
    $c create text 34 116 -text Paste -fill #3c4350 -font $ui
    writeGlyph $c cut 72 82; writeGlyph $c copy 72 106
    foreach x {92 410 600 840 1010} { $c create line $x 70 $x 132 -fill #dde1e8 }
    foreach {x t} {50 Clipboard 250 Font 505 Paragraph 720 Styles 925 Insert} { $c create text $x 130 -text $t -fill #8a93a3 -font {Helvetica 8} }
    # Font controls: real ttk widgets.
    ttk::combobox .w.ff -values {Georgia Garamond Helvetica Courier} -width 13 -font $ui
    .w.ff set Georgia
    place .w.ff -x 104 -y 72 -width 150 -height 24
    ttk::combobox .w.fs -values {10 11 12 14 16 18 24 30} -width 4 -font $ui
    .w.fs set 14
    place .w.fs -x 260 -y 72 -width 56 -height 24
    foreach {g x} {"A↑" 340 "A↓" 372} { $c create text $x 84 -text $g -fill #3c4350 -font {Helvetica 11} }
    # The B, I, U, S buttons; the canvas behind each lights up when used.
    foreach {k g f x} {B B {Georgia 13 bold} 116 I I {Georgia 13 italic} 146 U U {Georgia 13 underline} 176 S S {Georgia 13 overstrike} 206} {
        rrect $c [expr {$x-12}] 100 [expr {$x+12}] 124 4 -fill #f7f8fa -outline "" -tags wbtn$k
        $c create text $x 112 -text $g -fill #2a2f38 -font $f
    }
    $c create text 248 110 -text A -fill #2a2f38 -font {Georgia 13 bold}
    $c create rectangle 238 119 258 123 -fill #c0392b -outline "" -tags wfontcol
    $c create text 288 110 -text ab -fill #2a2f38 -font {Helvetica 10}
    $c create rectangle 276 119 300 123 -fill #ffe14d -outline ""
    $c create text 330 110 -text "x²" -fill #2a2f38 -font {Helvetica 11}
    $c create text 362 110 -text "x₂" -fill #2a2f38 -font {Helvetica 11}
    # Paragraph controls.
    foreach {k x} {bullets 444 numbers 476 left 444 center 476 right 508 justify 540} y {84 84 112 112 112 112} {
        if {$k eq "left"} { rrect $c 432 100 456 124 4 -fill #dbe6f7 -outline "" }
        writeGlyph $c $k $x $y
    }
    foreach {g x} {"⇤" 514 "⇥" 546 "¶" 578} { $c create text $x 84 -text $g -fill #3c4350 -font {Helvetica 12} }
    $c create text 580 112 -text "↕" -fill #3c4350 -font {Helvetica 12}
    # The style gallery.
    set x 608
    foreach {name f col} {Normal {Georgia 11} #2a2f38 Title {Georgia 15 bold} #1f2937 "Heading 1" {Helvetica 11 bold} #2b579a Quote {Georgia 11 italic} #2b579a} {
        rrect $c $x 72 [expr {$x+52}] 122 5 -fill #ffffff -outline #d4d9e1 -tags wsty$name
        $c create text [expr {$x+26}] 92 -text Aa -fill $col -font $f
        $c create text [expr {$x+26}] 112 -text $name -fill #6b7280 -font {Helvetica 8}
        incr x 56
    }
    # Insert group: real ttk buttons with glyphs drawn beside.
    foreach {k label x} {image Picture 846 table Table 886 comment Comment 926} {
        writeGlyph $c $k [expr {$x+24}] 90
        $c create text [expr {$x+24}] 112 -text $label -fill #3c4350 -font {Helvetica 9}
    }
    ttk::button .w.track -text "Track Changes" -width 13
    place .w.track -x 1030 -y 82 -height 30
    # The left sidebar: outline and page thumbnails.
    $c create rectangle 0 139 232 696 -fill #f3f5f8 -outline ""
    $c create line 232 139 232 696 -fill #d4d9e1
    $c create text 16 160 -anchor w -text "NAVIGATION" -fill #8a93a3 -font {Helvetica 9 bold}
    foreach {t x lab} {Headings 16 1 Pages 96 0 Results 160 0} {
        $c create text $x 184 -anchor w -text $t -fill [expr {$lab ? "#2b579a" : "#6b7280"}] -font {Helvetica 10 bold}
    }
    $c create line 16 196 80 196 -fill #2b579a -width 2
    set y 218
    foreach {t ind on} {"The Lamplighter" 0 1 "1. The hill town" 14 0 "2. The lane of lamps" 14 0 "3. A way home" 14 0 "Notes" 0 0} {
        if {$on} { rrect $c 10 [expr {$y-11}] 222 [expr {$y+11}] 4 -fill #dbe6f7 -outline "" }
        $c create text [expr {22+$ind}] $y -anchor w -text $t -fill [expr {$on ? "#1f3f7a" : "#3c4350"}] -font [expr {$ind ? {Helvetica 10} : {Helvetica 10 bold}}]
        incr y 26
    }
    $c create text 16 362 -anchor w -text "PAGES" -fill #8a93a3 -font {Helvetica 9 bold}
    foreach {x y on} {28 378 1 128 378 0 28 530 0} {
        $c create rectangle [expr {$x+2}] [expr {$y+2}] [expr {$x+82}] [expr {$y+128}] -fill #d6dae1 -outline ""
        $c create rectangle $x $y [expr {$x+80}] [expr {$y+126}] -fill white -outline [expr {$on ? "#2b579a" : "#d4d9e1"}] -width [expr {$on ? 2 : 1}]
        if {$on} { $c create rectangle [expr {$x+10}] [expr {$y+12}] [expr {$x+60}] [expr {$y+18}] -fill #4b5563 -outline "" }
        for {set k 0} {$k < 11} {incr k} { $c create line [expr {$x+10}] [expr {$y+28+$k*8}] [expr {$x+70-($k%4==3)*24}] [expr {$y+28+$k*8}] -fill #c3c8d0 }
    }
    # The right panel: format inspector.
    $c create rectangle 1048 139 1280 696 -fill #f3f5f8 -outline ""
    $c create line 1048 139 1048 696 -fill #d4d9e1
    $c create text 1064 160 -anchor w -text "FORMAT" -fill #8a93a3 -font {Helvetica 9 bold}
    rrect $c 1062 174 1266 200 6 -fill #e3e7ed -outline ""
    rrect $c 1064 176 1132 198 5 -fill white -outline ""
    foreach {t x} {Style 1098 Text 1166 Layout 1232} { $c create text $x 187 -text $t -fill #2a2f38 -font {Helvetica 10} }
    $c create text 1064 222 -anchor w -text "Paragraph style" -fill #6b7280 -font {Helvetica 9}
    rrect $c 1062 232 1266 260 5 -fill white -outline #d4d9e1
    $c create text 1074 246 -anchor w -text "Body" -fill #2a2f38 -font {Georgia 11} -tags wstyle
    $c create text 1254 246 -anchor e -text "▾" -fill #6b7280 -font {Helvetica 10}
    $c create text 1064 284 -anchor w -text Font -fill #6b7280 -font {Helvetica 9}
    rrect $c 1062 294 1266 320 5 -fill white -outline #d4d9e1
    $c create text 1074 307 -anchor w -text "Georgia  •  Regular  •  14 pt" -fill #2a2f38 -font {Helvetica 10} -tags wfont
    $c create text 1064 344 -anchor w -text "Spacing" -fill #6b7280 -font {Helvetica 9}
    foreach {t v y} {"Line" "1.15" 366 "Before" "4 pt" 392 "After" "8 pt" 418} {
        $c create text 1074 $y -anchor w -text $t -fill #2a2f38 -font {Helvetica 10}
        rrect $c 1190 [expr {$y-10}] 1266 [expr {$y+10}] 4 -fill white -outline #d4d9e1
        $c create text 1254 $y -anchor e -text $v -fill #2a2f38 -font {Helvetica 10}
    }
    $c create text 1064 452 -anchor w -text "Color" -fill #6b7280 -font {Helvetica 9}
    set x 1066
    foreach col {#1f2937 #2b579a #c0392b #d97706 #15803d #7c3aed #6b7280} {
        $c create oval $x 464 [expr {$x+20}] 484 -fill $col -outline "" -tags wsw$col
        incr x 28
    }
    $c create oval 1063 461 1089 487 -outline #2b579a -width 2 -tags wswring
    $c create text 1064 514 -anchor w -text "Writing goal" -fill #6b7280 -font {Helvetica 9}
    $c create line 1066 532 1262 532 -fill #dde1e8 -width 6 -capstyle round
    $c create line 1066 532 1180 532 -fill #2b579a -width 6 -capstyle round -tags wgoal
    $c create text 1066 552 -anchor w -text "1,000 words by Friday" -fill #6b7280 -font {Helvetica 9}
    rrect $c 1062 576 1266 676 8 -fill #fff8e6 -outline #f5d48a
    $c create text 1074 592 -anchor w -text "Comment  •  Ada R." -fill #92400e -font {Helvetica 9 bold}
    $c create text 1074 608 -anchor nw -width 180 -text "Love this opening line. Maybe bold the last phrase?" -fill #4b3a12 -font {Helvetica 10}
    # The ruler.
    $c create rectangle 233 139 1047 162 -fill #f7f8fa -outline ""
    $c create rectangle 312 143 968 159 -fill #ffffff -outline #dde1e8
    for {set i 0} {$i <= 64} {incr i} {
        set x [expr {312 + $i * 10.25}]
        set h [expr {$i % 8 == 0 ? 6 : ($i % 4 == 0 ? 4 : 2)}]
        $c create line $x [expr {159-$h}] $x 159 -fill #9aa2b1
        if {$i % 8 == 0 && $i > 0 && $i < 64} { $c create text $x 148 -text [expr {$i/8}] -fill #6b7280 -font {Helvetica 7} }
    }
    $c create polygon 356 143 364 143 360 149 -fill #2b579a
    $c create polygon 356 159 364 159 360 153 -fill #2b579a
    $c create polygon 920 159 928 159 924 153 -fill #2b579a
    # The page, with a soft shadow, running off the bottom.
    shadow $c 312 172 968 760 2 #e9ecf1 14
    $c create rectangle 312 172 968 760 -fill white -outline #d9dde4
    # The status bar.
    $c create rectangle 0 696 1280 720 -fill #284f99 -outline ""
    $c create text 14 708 -anchor w -text "Page 1 of 3" -fill #e6edf9 -font {Helvetica 9}
    $c create text 110 708 -anchor w -text "0 words" -fill #e6edf9 -font {Helvetica 9} -tags wwords
    $c create text 220 708 -anchor w -text "English (US)" -fill #e6edf9 -font {Helvetica 9}
    $c create text 320 708 -anchor w -text "✓ No issues" -fill #bfe3c6 -font {Helvetica 9}
    $c create text 1040 708 -anchor e -text "Focus   Read   Print   Web" -fill #e6edf9 -font {Helvetica 9}
    $c create line 1080 708 1220 708 -fill #6f8fcb -width 2
    $c create oval 1144 703 1154 713 -fill white -outline ""
    $c create text 1268 708 -anchor e -text "110%" -fill #e6edf9 -font {Helvetica 9}
    # The text: a real text widget on the page.
    text .w.t -wrap word -borderwidth 0 -highlightthickness 0 -font {Georgia 14} -padx 0 -pady 0 \
        -spacing1 4 -spacing3 8 -background white -foreground #2a2f38 -insertwidth 2 \
        -insertbackground #2b579a -insertofftime 0 -selectbackground #cfe0ff -cursor xterm
    place .w.t -x 368 -y 214 -width 552 -height 482
    set t .w.t
    $t tag configure h1 -font {Georgia 30 bold} -foreground #1f2937 -spacing3 2
    $t tag configure sub -font {Georgia 13 italic} -foreground #6b7280 -spacing3 18
    $t tag configure h2 -font {Helvetica 13 bold} -foreground #2b579a -spacing1 14
    $t tag configure it -font {Georgia 14 italic}
    $t tag configure b -font {Georgia 14 bold} -foreground #c0392b
    $t tag configure q -lmargin1 26 -lmargin2 26 -foreground #2b579a -font {Georgia 15 italic}
    $t tag configure hl -background #cfe0ff
    $t insert end "The Lamplighter\n" h1 "A short story by M. Hale\n" sub "1. The hill town\n" h2
    $t insert end "Night came early to the hill town. Each lamp along the lane waited, dark and patient, for a flame that only one small traveler carried.\n\n" {} \
        "“One lamp is a light. A lane of lamps is a way home.”\n\n" q
    $t mark set insert end-1c
    focus $t
    set ::wtext "She lifted her lamp up, and the lane began to glow."
    set ::wbase 82
    writeWords $c
    # A short timeline: select a phrase and set it in italics, then type,
    # then select the last words and make them bold and red.
    writeSelect $c it "small traveler" 60 0
    later 400 [list writeType $c 0]
    later 600 [list writeBlink $c 0]
    writeGoal $c 0
}
proc writeWords {c} {
    set n [llength [regexp -all -inline {\S+} [.w.t get 1.0 end]]]
    $c itemconfigure wwords -text "[expr {$n + 1186}] words"
}
proc writeBlink {c n} {
    .w.t configure -insertbackground [expr {$n % 2 ? "#ffffff" : "#2b579a"}]
    later 400 [list writeBlink $c [incr n]]
}
proc writeGoal {c n} {
    $c coords wgoal 1066 532 [expr {1180 + min(40, $n * 0.4)}] 532
    if {$n < 100} { later 33 [list writeGoal $c [incr n]] }
}
# Sweep a selection across PHRASE, light the button, then apply TAG.
proc writeSelect {c tag phrase step k} {
    set t .w.t
    set i [$t search $phrase 1.0 end]
    if {$i eq ""} return
    set len [string length $phrase]
    set m [expr {min($len, $k * 3)}]
    $t tag remove hl 1.0 end
    $t tag add hl $i "$i + $m chars"
    $t mark set insert "$i + $m chars"
    if {$m < $len} { later 16 [list writeSelect $c $tag $phrase $step [incr k]]; return }
    set btn [expr {$tag eq "it" ? "I" : "B"}]
    later 50 [list $c itemconfigure wbtn$btn -fill #c7d7f2]
    later 110 [list apply {{c t tag i len btn} {
        $t tag add $tag $i "$i + $len chars"
        if {$tag eq "b"} {
            $c itemconfigure wfont -text "Georgia  •  Bold  •  14 pt"
            $c coords wswring 1091 461 1117 487
            $c itemconfigure wfontcol -fill #c0392b
        } else {
            $c itemconfigure wfont -text "Georgia  •  Italic  •  14 pt"
        }
    }} $c $t $tag $i $len $btn]
    later 260 [list apply {{c t btn tag} {
        $t tag remove hl 1.0 end
        if {$tag eq "it"} { $c itemconfigure wbtn$btn -fill #f7f8fa; $t mark set insert end-1c; $c itemconfigure wfont -text "Georgia  •  Regular  •  14 pt" }
    }} $c $t $btn $tag]
}
proc writeType {c i} {
    set t .w.t
    if {$i == 0} { $t mark set insert end-1c; $t tag remove hl 1.0 end; $c itemconfigure wstyle -text "Body" }
    if {$i < [string length $::wtext]} {
        $t insert insert [string index $::wtext $i]
        $t configure -insertbackground #2b579a
        $t see insert
        if {[string index $::wtext $i] eq " "} { writeWords $c }
        later 60 [list writeType $c [incr i]]
    } else {
        writeWords $c
        writeSelect $c b "began to glow" 16 0
    }
}
