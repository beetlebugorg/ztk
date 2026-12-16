# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 1. Listen: a music player. A concept mock-up: it looks like an app and only
# plays a demo.

# Cover art: a gradient and shapes from a seed, so each album differs.
proc cover {c x y sz seed {tag ""}} {
    set h1 [expr {fmod($seed * 0.137, 1.0)}]
    set h2 [expr {fmod($h1 + 0.18 + 0.1 * ($seed % 3), 1.0)}]
    set step [expr {max(2, int($sz / 30))}]
    for {set k 0} {$k < $sz} {incr k $step} {
        $c create rectangle $x [expr {$y+$k}] [expr {$x+$sz}] [expr {$y+min($sz,$k+$step)}] -fill [mix [hsv $h1 0.75 0.95] [hsv $h2 0.8 0.45] [expr {$k/double($sz)}]] -outline "" -tags $tag
    }
    switch [expr {$seed % 4}] {
        0 { $c create oval [expr {$x+$sz*0.25}] [expr {$y+$sz*0.2}] [expr {$x+$sz*0.75}] [expr {$y+$sz*0.7}] -fill [hsv $h2 0.5 1.0] -outline "" -tags $tag }
        1 { for {set i 0} {$i < 5} {incr i} { $c create line $x [expr {$y+$sz*(0.45+$i*0.1)}] [expr {$x+$sz*0.5}] [expr {$y+$sz*(0.35+$i*0.1)}] [expr {$x+$sz}] [expr {$y+$sz*(0.45+$i*0.1)}] -smooth 1 -fill [hsv $h1 0.3 1.0] -width [expr {max(1,$sz/60)}] -tags $tag } }
        2 { $c create polygon [expr {$x}] [expr {$y+$sz}] [expr {$x+$sz*0.45}] [expr {$y+$sz*0.35}] [expr {$x+$sz*0.7}] [expr {$y+$sz*0.7}] [expr {$x+$sz*0.85}] [expr {$y+$sz*0.5}] [expr {$x+$sz}] [expr {$y+$sz}] -fill [hsv $h2 0.7 0.25] -outline "" -tags $tag }
        3 { foreach f {0.15 0.3 0.45} { $c create oval [expr {$x+$sz*$f}] [expr {$y+$sz*$f}] [expr {$x+$sz*(1-$f)}] [expr {$y+$sz*(1-$f)}] -outline [hsv $h1 0.4 1.0] -width [expr {max(1,$sz/50)}] -tags $tag } }
    }
}
proc sceneMusic {} {
    set c [stage #000000]
    # The top bar.
    foreach x {28 64} t {prev next} { $c create oval [expr {$x-14}] 22 [expr {$x+14}] 50 -fill #121212 -outline ""; icon $c $t $x 36 #8a8a8a 0.8 }
    rrect $c 400 16 880 56 20 -fill #1f1f1f -outline ""
    icon $c search 424 36 #b3b3b3
    $c create text 446 36 -anchor w -text "What do you want to play?" -fill #8a8a8a -font {Helvetica 12}
    $c create oval 1222 18 1258 54 -fill #1f1f1f -outline ""
    $c create oval 1228 24 1252 48 -fill #f59e0b -outline ""
    $c create text 1240 36 -text J -fill black -font {Helvetica 12 bold}
    $c create text 1190 36 -text "Install app" -fill #b3b3b3 -font {Helvetica 11 bold} -anchor e
    # The library.
    rrect $c 8 68 300 612 10 -fill #121212 -outline ""
    icon $c lib 30 96 #b3b3b3
    $c create text 46 96 -anchor w -text "Your Library" -fill #e0e0e0 -font {Helvetica 13 bold}
    $c create text 286 96 -anchor e -text "+" -fill #b3b3b3 -font {Helvetica 18}
    set x 22
    foreach chip {Playlists Artists Albums} {
        set w [expr {[font measure {Helvetica 11 bold} $chip] + 24}]
        rrect $c $x 118 [expr {$x+$w}] 146 14 -fill #232323 -outline ""
        $c create text [expr {$x+$w/2}] 132 -text $chip -fill white -font {Helvetica 11 bold}
        incr x [expr {$w + 8}]
    }
    set y 166
    foreach {t sub seed} {"Liked Songs" "Playlist • 412 songs" 7 "Late Night Drive" "Playlist • ztk" 2 "Tcl & Chill" "Playlist • jeremy" 9 "Synthwave 84" "Playlist • Retro" 4 "Focus Flow" "Playlist • ztk" 13 "Indie Mornings" "Playlist • Sunny" 6 "The Widgets" "Artist" 11 "Canvas Dreams" "Album • The Widgets" 3} {
        if {$t eq "Canvas Dreams"} { rrect $c 14 [expr {$y-6}] 294 [expr {$y+54}] 6 -fill #232323 -outline "" }
        cover $c 22 $y 48 $seed
        $c create text 82 [expr {$y+14}] -anchor w -text $t -fill [expr {$t eq "Canvas Dreams" ? "#1ed760" : "white"}] -font {Helvetica 12 bold}
        $c create text 82 [expr {$y+34}] -anchor w -text $sub -fill #a7a7a7 -font {Helvetica 10}
        if {$t eq "Canvas Dreams"} { for {set i 0} {$i < 4} {incr i} { $c create rectangle [expr {268+$i*5}] [expr {$y+26}] [expr {271+$i*5}] [expr {$y+26}] -fill #1ed760 -outline "" -tags sbar$i } }
        incr y 60
    }
    # The main panel, with a gradient from the color of the album.
    rrect $c 308 68 1000 612 10 -fill #121212 -outline ""
    vgrad $c 308 74 1000 330 #4a2a7a #121212 6
    rrect $c 308 68 1000 80 10 -fill #4a2a7a -outline ""
    set x 324
    foreach chip {All Music Podcasts} on {1 0 0} {
        set w [expr {[font measure {Helvetica 11 bold} $chip] + 26}]
        rrect $c $x 92 [expr {$x+$w}] 122 15 -fill [expr {$on ? "white" : "#3a3150"}] -outline ""
        $c create text [expr {$x+$w/2}] 107 -text $chip -fill [expr {$on ? "black" : "white"}] -font {Helvetica 11 bold}
        incr x [expr {$w + 8}]
    }
    set names {"Neon Skies" "Midnight Tcl" "Canvas Dreams" "Event Loop" "Grid Lines" "Ember Glow" "Daily Mix 1" "Discover Weekly"}
    for {set i 0} {$i < 8} {incr i} {
        set x [expr {324 + ($i % 4) * 167}]; set y [expr {136 + ($i / 4) * 62}]
        rrect $c $x $y [expr {$x+159}] [expr {$y+54}] 5 -fill #3b3346 -outline "" -tags tile$i
        cover $c $x $y 54 [expr {$i * 5 + 1}]
        $c create text [expr {$x+64}] [expr {$y+27}] -anchor w -text [lindex $names $i] -fill white -font {Helvetica 11 bold} -width 92
    }
    $c create oval 0 0 0 0 -fill #1ed760 -outline "" -tags hovplay
    $c create polygon 0 0 0 0 0 0 -fill black -tags hovtri
    $c create text 324 284 -anchor w -text "Made for you" -fill white -font {Helvetica 20 bold}
    $c create text 984 284 -anchor e -text "Show all" -fill #a7a7a7 -font {Helvetica 11 bold}
    set descs {"The Widgets, Pixel Owls and more" "New music from artists you love" "Ember, Canvas Dreams, Grid" "Calm beats for deep work" "Your favorite songs, live"}
    for {set i 0} {$i < 4} {incr i} {
        set x [expr {324 + $i * 168}]
        cover $c $x 306 150 [expr {$i * 7 + 3}] art$i
        rrect $c [expr {$x+8}] 312 [expr {$x+62}] 330 4 -fill #000000 -outline ""
        $c create text [expr {$x+35}] 321 -text "DAILY" -fill white -font {Helvetica 8 bold}
        $c create text $x 474 -anchor w -text "Daily Mix [expr {$i+1}]" -fill white -font {Helvetica 12 bold}
        $c create text $x 500 -anchor nw -text [lindex $descs $i] -fill #a7a7a7 -font {Helvetica 10} -width 150
    }
    # Now playing.
    rrect $c 1008 68 1272 612 10 -fill #121212 -outline ""
    $c create text 1024 96 -anchor w -text "Canvas Dreams" -fill white -font {Helvetica 13 bold}
    icon $c dots 1250 96 #b3b3b3
    cover $c 1024 120 232 3 bigart
    $c create text 1024 380 -anchor w -text "Canvas Dreams" -fill white -font {Helvetica 20 bold}
    $c create text 1024 408 -anchor w -text "The Widgets" -fill #a7a7a7 -font {Helvetica 12}
    icon $c heart 1248 392 #1ed760 1.1
    rrect $c 1024 432 1256 600 8 -fill #242424 -outline ""
    $c create text 1038 452 -anchor w -text "About the artist" -fill white -font {Helvetica 11 bold}
    $c create text 1038 478 -anchor nw -text "2,417,883 monthly listeners\nThe Widgets make songs\nwith one Tcl script and\na lot of canvas items." -fill #b3b3b3 -font {Helvetica 10}
    # The player bar.
    cover $c 14 628 64 3
    $c create text 90 648 -anchor w -text "Canvas Dreams" -fill white -font {Helvetica 12 bold}
    $c create text 90 670 -anchor w -text "The Widgets" -fill #a7a7a7 -font {Helvetica 10}
    icon $c heart 214 660 #1ed760
    icon $c prev 590 652 #b3b3b3
    icon $c next 690 652 #b3b3b3
    $c create text 550 652 -text "⇄" -fill #1ed760 -font {Helvetica 14}
    $c create text 730 652 -text "↻" -fill #b3b3b3 -font {Helvetica 14}
    $c create oval 622 634 658 670 -fill white -outline "" -tags playbtn
    icon $c pause 640 652 black 0.9
    $c create line 460 694 820 694 -fill #4d4d4d -width 4 -capstyle round
    $c create line 460 694 461 694 -fill white -width 4 -capstyle round -tags prog
    $c create oval 0 0 0 0 -fill white -outline "" -tags progknob
    $c create text 448 694 -anchor e -text "1:12" -fill #a7a7a7 -font {Helvetica 9} -tags tc
    $c create text 832 694 -anchor w -text "3:41" -fill #a7a7a7 -font {Helvetica 9}
    foreach t {"♫" "≡" "▣"} x {1080 1108 1136} { $c create text $x 662 -text $t -fill #b3b3b3 -font {Helvetica 13} }
    $c create text 1160 662 -text "\u{1F50A}" -fill #b3b3b3 -font {Helvetica 11}
    $c create line 1176 662 1262 662 -fill #4d4d4d -width 4 -capstyle round
    $c create line 1176 662 1236 662 -fill white -width 4 -capstyle round
    musicAnim $c 0
}
proc musicAnim {c n} {
    set x [expr {460 + min(360, 130 + $n * 1.1)}]
    $c coords prog 460 694 $x 694
    $c coords progknob [expr {$x-6}] 688 [expr {$x+6}] 700
    $c itemconfigure tc -text [format "1:%02d" [expr {12 + $n / 30}]]
    for {set i 0} {$i < 4} {incr i} {
        set h [expr {4 + 12 * abs(sin($n * 0.25 + $i * 1.7))}]
        lassign [$c coords sbar$i] x0 y0 x1 y1
        $c coords sbar$i $x0 [expr {$y1 - $h}] $x1 $y1
    }
    # A hover moves over the tiles and shows the green play button.
    set i [expr {($n / 18) % 8}]
    for {set k 0} {$k < 8} {incr k} { $c itemconfigure tile$k -fill [expr {$k == $i ? "#4d4459" : "#3b3346"}] }
    set x [expr {324 + ($i % 4) * 167 + 130}]; set y [expr {136 + ($i / 4) * 62 + 27}]
    $c coords hovplay [expr {$x-16}] [expr {$y-16}] [expr {$x+16}] [expr {$y+16}]
    $c coords hovtri [expr {$x-5}] [expr {$y-7}] [expr {$x+7}] $y [expr {$x-5}] [expr {$y+7}]
    $c move art[expr {($n / 25) % 4}] 0 [expr {sin($n * 0.25) * 0.8}]
    later 33 [list musicAnim $c [incr n]]
}
