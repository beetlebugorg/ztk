# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 10. Shine: a photo editor. A concept mock-up: it looks like an app and only
# plays a demo.
#
# The photo is painted from canvas items: bands of sky and lake, a sun
# glow, layered mountains with their reflections, and a dark shore of
# trees. Each item is made twice, a "before" copy and an "after" copy,
# and the split line clips both by clamping their x coordinates, so the
# edits show on one side only.

set ::phoX0 210; set ::phoY0 60; set ::phoX1 910; set ::phoY1 530

# A color from a list of stops {t color t color ...} at T.
proc photoGrad {stops t} {
    foreach {ta ca} [lrange $stops 0 end-2] {tb cb} [lrange $stops 2 end] {
        if {$tb eq ""} break
        if {$t <= $tb} { return [mix $ca $cb [expr {max(0.0, ($t - $ta) / double($tb - $ta))}]] }
    }
    return [lindex $stops end]
}
proc photoSky {t} { photoGrad {0.0 #172a58 0.42 #4d5c9c 0.72 #c97a78 0.9 #f2a46c 1.0 #ffd59a} $t }
proc photoClamp {pts a b} {
    set out {}
    foreach {x y} $pts { lappend out [expr {$x < $a ? $a : ($x > $b ? $b : $x)}] $y }
    return $out
}
# One element of the photo: a polygon made twice, before and after.
proc photoEl {c pts col} {
    set xs {}; set ys {}
    foreach {x y} $pts { lappend xs $x; lappend ys $y }
    set xs [lsort -real $xs]; set ys [lsort -real $ys]
    set x0 [lindex $xs 0]; set x1 [lindex $xs end]; set y0 [lindex $ys 0]; set y1 [lindex $ys end]
    set b [$c create polygon $pts -fill $col -outline "" -tags pimg]
    set a [$c create polygon $pts -fill $col -outline "" -tags pimg]
    scan $col #%2x%2x%2x r g bl
    set w [expr {($x1 - $x0) * ($y1 - $y0) * ([llength $pts] > 8 ? 0.55 : 1.0)}]
    lappend ::pho(els) [list $b $a $pts $r $g $bl $x0 $x1 $w [expr {($y0 + $y1) / 2.0}]]
}
proc photoBand {c x0 y0 x1 y1 col} { photoEl $c [list $x0 $y0 $x1 $y0 $x1 $y1 $x0 $y1] $col }
proc photoRidge {x amp ph} {
    set u [expr {$x * 0.011 + $ph}]
    expr {$amp * (0.5 + 0.28 * (1 - abs(sin($u))) + 0.16 * sin($u * 2.3 + 1.1) + 0.06 * sin($u * 7.1))}
}
proc photoPaint {c} {
    set X0 $::phoX0; set Y0 $::phoY0; set X1 $::phoX1; set Y1 $::phoY1
    set hz [expr {$Y0 + 268}]
    set sx [expr {$X0 + 455}]; set sy [expr {$hz - 70}]
    # Sky in 3 px bands.
    for {set y $Y0} {$y < $hz} {incr y 3} {
        photoBand $c $X0 $y $X1 [expr {min($hz, $y + 3)}] [photoSky [expr {($y - $Y0) / double($hz - $Y0)}]]
    }
    # The sun and its glow, rings of the sky color warmed toward white.
    set base [photoSky [expr {($sy - $Y0) / double($hz - $Y0)}]]
    for {set k 0} {$k < 14} {incr k} {
        set f [expr {$k / 13.0}]
        set r [expr {130 * pow(1 - $f, 1.6) + 16}]
        set col [mix $base #fff3d2 [expr {$k == 13 ? 1.0 : 0.08 + 0.75 * $f * $f}]]
        set pts {}
        for {set i 0} {$i < 36} {incr i} {
            set a [expr {$i * 6.28318 / 36}]
            lappend pts [expr {$sx + $r * cos($a)}] [expr {$sy + $r * 0.92 * sin($a)}]
        }
        photoEl $c $pts $col
    }
    # The lake: the sky turned over, darker with depth.
    for {set y $hz} {$y < $Y1} {incr y 3} {
        set t [expr {($y - $hz) / double($Y1 - $hz)}]
        photoBand $c $X0 $y $X1 [expr {min($Y1, $y + 3)}] [mix [mix [photoSky [expr {1.0 - $t * 0.85}]] #000000 0.18] #0a1626 [expr {$t * 0.55}]]
    }
    # The sun on the water.
    for {set i 0} {$i < 16} {incr i} {
        set y [expr {$hz + 8 + $i * 9 + $i * $i * 0.4}]
        set w [expr {46 - $i * 2.2 + 8 * sin($i * 1.7)}]
        set off [expr {6 * sin($i * 2.9)}]
        photoBand $c [expr {$sx - $w + $off}] $y [expr {$sx + $w + $off}] [expr {$y + 2}] [mix #ffd9a0 #e8936a [expr {$i / 16.0}]]
    }
    # Mountains, far to near, each with its reflection.
    foreach amp {165 120 82 46} ph {0.3 2.1 4.0 5.6} col {#a084a8 #6f5d8c #3e3c64 #222740} {
        set top {}; set bot {}
        for {set x $X0} {$x <= $X1} {incr x 7} {
            set h [photoRidge $x $amp $ph]
            lappend top $x [expr {$hz - $h}]
            lappend bot $x [expr {min($Y1, $hz + $h * 0.85)}]
        }
        photoEl $c [concat $top [list $X1 $hz $X0 $hz]] $col
        photoEl $c [concat $bot [list $X1 $hz $X0 $hz]] [mix $col #0a1626 0.42]
        # A haze line where each range meets the water.
        photoBand $c $X0 [expr {$hz - 1}] $X1 [expr {$hz + 1}] [mix $col #f2a46c 0.25]
    }
    # The shore and its trees.
    set shore [list $X0 [expr {$Y1 - 92}]]
    for {set x $X0} {$x <= $X0 + 330} {incr x 10} {
        set u [expr {($x - $X0) / 330.0}]
        lappend shore $x [expr {$Y1 - 92 + 92 * $u * $u + 6 * sin($x * 0.09)}]
    }
    lappend shore $X0 $Y1
    photoEl $c $shore #0c1410
    photoEl $c [list [expr {$X1 - 170}] $Y1 [expr {$X1 - 90}] [expr {$Y1 - 26}] $X1 [expr {$Y1 - 40}] $X1 $Y1] #0c1410
    foreach tx {14 38 60 92 118 150 176 214 248 286} th {178 150 196 132 160 120 104 92 70 50} {
        set x [expr {$X0 + $tx}]
        set u [expr {$tx / 330.0}]
        set gy [expr {$Y1 - 92 + 92 * $u * $u}]
        for {set k 0} {$k < 4} {incr k} {
            set w [expr {$th * (0.2 - $k * 0.035)}]
            set y0 [expr {$gy - $th + $k * $th * 0.22}]
            photoEl $c [list $x $y0 [expr {$x + $w}] [expr {$y0 + $th * 0.42}] [expr {$x - $w}] [expr {$y0 + $th * 0.42}]] [mix #0f1d16 #1d3326 [expr {$k / 4.0}]]
        }
        photoBand $c [expr {$x - 2}] [expr {$gy - 12}] [expr {$x + 2}] [expr {$gy + 2}] #0a0f0c
    }
}
# A small painted landscape for the filmstrip and navigator.
proc photoThumb {c x y w h seed} {
    set h1 [expr {fmod(0.55 + $seed * 0.21, 1.0)}]
    set top [hsv $h1 0.55 0.45]; set bot [hsv [expr {$h1 + 0.45}] 0.45 0.95]
    set hz [expr {int($y + $h * 0.6)}]
    vgrad $c $x $y [expr {$x + $w}] $hz $top $bot 3
    vgrad $c $x $hz [expr {$x + $w}] [expr {$y + $h}] [mix $bot #000000 0.3] [mix $top #000000 0.5] 3
    set sx [expr {$x + $w * (0.3 + 0.4 * fmod($seed * 0.37, 1.0))}]
    $c create oval [expr {$sx - 6}] [expr {$hz - 22}] [expr {$sx + 6}] [expr {$hz - 10}] -fill [mix $bot #ffffff 0.6] -outline ""
    foreach a {0.42 0.26} k {0.6 0.85} {
        set pts [list $x $hz]
        for {set i 0} {$i <= 8} {incr i} {
            lappend pts [expr {$x + $w * $i / 8.0}] [expr {$hz - $h * $a * (0.5 + 0.5 * abs(sin($i * 1.3 + $seed + $k * 3)))}]
        }
        lappend pts [expr {$x + $w}] $hz
        $c create polygon $pts -fill [mix $top #000000 $k] -outline ""
    }
}
# The edit applied to one color: exposure, contrast, warmth, saturation,
# and a vignette from the distance D to the center.
proc photoAdj {r g b d} {
    set m [expr {pow(2.0, $::pho(v0))}]
    set k [expr {1.0 + $::pho(v1) / 70.0}]
    set w [expr {($::pho(v2) - 5200) / 1150.0 * 22}]
    set s [expr {1.0 + $::pho(v3) / 45.0}]
    set v [expr {1.0 + $::pho(v4) / 100.0 * 0.8 * $d * $d}]
    set r [expr {$r * $m + $w}]; set g [expr {$g * $m + $w * 0.3}]; set b [expr {$b * $m - $w}]
    set r [expr {($r - 118) * $k + 118}]; set g [expr {($g - 118) * $k + 118}]; set b [expr {($b - 118) * $k + 118}]
    set l [expr {0.3 * $r + 0.59 * $g + 0.11 * $b}]
    list [expr {max(0, min(255, ($l + ($r - $l) * $s) * $v))}] [expr {max(0, min(255, ($l + ($g - $l) * $s) * $v))}] [expr {max(0, min(255, ($l + ($b - $l) * $s) * $v))}]
}
proc photoRecolor {c} {
    set cy [expr {($::phoY0 + $::phoY1) / 2.0}]
    for {set i 0} {$i < 48} {incr i} { foreach ch {hr hg hb hl} { set H($ch,$i) 0 } }
    foreach el $::pho(els) {
        lassign $el b a pts r g bl x0 x1 w ey
        set d [expr {abs($ey - $cy) / 235.0 * 0.8 + abs(($x0 + $x1) / 2.0 - 560) / 350.0 * ($x1 - $x0 < 600 ? 0.7 : 0.2)}]
        lassign [photoAdj $r $g $bl $d] r g bl
        $c itemconfigure $a -fill [hex $r $g $bl]
        set w [expr {sqrt($w)}]
        set q [expr {int($r * 47 / 255)}]; set H(hr,$q) [expr {$H(hr,$q) + $w}]
        set q [expr {int($g * 47 / 255)}]; set H(hg,$q) [expr {$H(hg,$q) + $w}]
        set q [expr {int($bl * 47 / 255)}]; set H(hb,$q) [expr {$H(hb,$q) + $w}]
        set li [expr {int((0.3 * $r + 0.59 * $g + 0.11 * $bl) * 47 / 255)}]
        set H(hl,$li) [expr {$H(hl,$li) + $w}]
    }
    # Smooth each channel and draw it as a soft filled curve.
    $c delete hist
    set hx0 946; set hx1 1252; set hy1 182
    foreach ch {hl hb hg hr} col {#6a6a6a #3b5fbf #3f9a4f #c0473f} {
        set sm {}; set mx 1.0
        for {set i 0} {$i < 48} {incr i} {
            set v 0.0
            for {set j -3} {$j <= 3} {incr j} {
                set q [expr {max(0, min(47, $i + $j))}]
                set v [expr {$v + $H($ch,$q) * exp(-$j * $j / 4.0)}]
            }
            lappend sm $v; set mx [expr {max($mx, $v)}]
        }
        set pts [list $hx0 $hy1]
        foreach v $sm i [lsearch -all $sm *] {
            lappend pts [expr {$hx0 + ($hx1 - $hx0) * $i / 47.0}] [expr {$hy1 - 108 * pow($v / $mx, 0.8)}]
        }
        lappend pts $hx1 $hy1
        if {$ch eq "hl"} {
            $c create polygon $pts -fill #3a3a3a -outline "" -smooth 1 -tags hist
        } else {
            $c create line [lrange $pts 2 end-2] -fill $col -width 2 -smooth 1 -tags hist
        }
    }
    $c raise histgrid
}
proc photoSplit {c s} {
    set X0 $::phoX0; set X1 $::phoX1
    set i 0
    foreach el $::pho(els) {
        lassign $el b a pts r g bl x0 x1
        set st [expr {$s <= $x0 ? 0 : ($s >= $x1 ? 1 : 2)}]
        if {$st == 2 || $::pho(st,$i) != $st} {
            $c coords $b [photoClamp $pts $X0 $s]
            $c coords $a [photoClamp $pts $s $X1]
            set ::pho(st,$i) $st
        }
        incr i
    }
    $c coords splitline $s $::phoY0 $s $::phoY1
    $c coords splitknob [expr {$s - 15}] 280 [expr {$s + 15}] 310
    $c coords splitl [expr {$s - 4}] 289 [expr {$s - 10}] 295 [expr {$s - 4}] 301
    $c coords splitr [expr {$s + 4}] 289 [expr {$s + 10}] 295 [expr {$s + 4}] 301
    $c coords lblB [expr {$s - 12}] 78
    $c coords lblA [expr {$s + 12}] 78
}
proc scenePhoto {} {
    set c [stage #1b1b1d]
    set ::pho(els) {}
    # The top bar with its modules.
    $c create rectangle 0 0 1280 44 -fill #131315 -outline ""
    $c create oval 18 13 36 31 -fill "" -outline #f5b642 -width 3
    $c create oval 24 19 30 25 -fill #f5b642 -outline ""
    $c create text 46 22 -anchor w -text "Lumen" -fill #e8e8e8 -font {Helvetica 14 bold}
    set x 560
    foreach m {Library Develop Map Print Share} {
        $c create text $x 22 -text $m -fill [expr {$m eq "Develop" ? "#ffffff" : "#77777c"}] -font [list Helvetica 12 [expr {$m eq "Develop" ? "bold" : "normal"}]]
        if {$m eq "Develop"} { $c create rectangle [expr {$x - 30}] 40 [expr {$x + 30}] 43 -fill #f5b642 -outline "" }
        incr x 92
    }
    $c create text 1262 22 -anchor e -text "Lake at dusk.raw  -  24 MP" -fill #77777c -font {Helvetica 11}
    # The left panel: navigator and presets.
    $c create rectangle 0 44 196 548 -fill #202023 -outline ""
    $c create text 14 64 -anchor w -text "NAVIGATOR" -fill #8c8c92 -font {Helvetica 9 bold}
    photoThumb $c 14 78 168 108 3
    $c create rectangle 60 100 140 160 -outline #f5b642 -width 1
    $c create text 14 212 -anchor w -text "PRESETS" -fill #8c8c92 -font {Helvetica 9 bold}
    set y 238
    foreach p {"Golden Hour" "Soft Matte" "Alpine Clear" "Dusk Warm" "Film 400" "Cool Fade" "Mono Deep"} {
        if {$p eq "Dusk Warm"} { rrect $c 8 [expr {$y - 12}] 188 [expr {$y + 12}] 6 -fill #2e2e33 -outline "" }
        $c create oval 18 [expr {$y - 4}] 26 [expr {$y + 4}] -fill [expr {$p eq "Dusk Warm" ? "#f5b642" : "#4a4a50"}] -outline ""
        $c create text 36 $y -anchor w -text $p -fill [expr {$p eq "Dusk Warm" ? "#ffffff" : "#b4b4ba"}] -font {Helvetica 11}
        incr y 30
    }
    $c create text 14 470 -anchor w -text "HISTORY" -fill #8c8c92 -font {Helvetica 9 bold}
    $c create text 14 494 -anchor w -text "Import" -fill #b4b4ba -font {Helvetica 10}
    $c create text 14 514 -anchor w -text "Crop 16:9" -fill #b4b4ba -font {Helvetica 10}
    # The photo, with a soft frame.
    shadow $c $::phoX0 $::phoY0 $::phoX1 $::phoY1 2 #1b1b1d 12
    photoPaint $c
    # Crop guides: thirds and corner brackets.
    set X0 $::phoX0; set Y0 $::phoY0; set X1 $::phoX1; set Y1 $::phoY1
    foreach f {0.3333 0.6667} {
        set gx [expr {$X0 + ($X1 - $X0) * $f}]; set gy [expr {$Y0 + ($Y1 - $Y0) * $f}]
        $c create line $gx $Y0 $gx $Y1 -fill #d8d8d8 -width 1 -tags crop
        $c create line $X0 $gy $X1 $gy -fill #d8d8d8 -width 1 -tags crop
    }
    foreach {cx cy dx dy} [list $X0 $Y0 1 1 $X1 $Y0 -1 1 $X0 $Y1 1 -1 $X1 $Y1 -1 -1] {
        $c create line [expr {$cx + 26 * $dx}] $cy $cx $cy $cx [expr {$cy + 26 * $dy}] -fill white -width 4 -tags crop
    }
    $c create rectangle $X0 $Y0 $X1 $Y1 -outline #e6e6e6 -width 1 -tags crop
    # The before and after split.
    $c create line $X1 $Y0 $X1 $Y1 -fill white -width 2 -tags splitline
    $c create oval 0 0 1 1 -fill white -outline "" -tags splitknob
    $c create polygon 0 0 1 1 0 1 -fill #222 -tags splitl
    $c create polygon 0 0 1 1 0 1 -fill #222 -tags splitr
    $c create text 0 0 -anchor e -text "BEFORE" -fill white -font {Helvetica 9 bold} -tags lblB
    $c create text 0 0 -anchor w -text "AFTER" -fill white -font {Helvetica 9 bold} -tags lblA
    # The filmstrip.
    $c create rectangle 0 548 920 720 -fill #141416 -outline ""
    $c create text 14 566 -anchor w -text "Folder: Highlands  -  9 photos  -  1 selected" -fill #8c8c92 -font {Helvetica 10}
    for {set i 0} {$i < 9} {incr i} {
        set tx [expr {14 + $i * 100}]
        photoThumb $c $tx 584 92 62 [expr {$i * 3 + 1}]
        if {$i == 4} { $c create rectangle [expr {$tx - 3}] 581 [expr {$tx + 95}] 649 -outline #f5b642 -width 3 -tags sel }
        foreach k {0 1 2 3 4} { $c create text [expr {$tx + 6 + $k * 9}] 662 -anchor w -text "★" -fill [expr {$k < (($i * 7) % 5) + 1 ? "#d9d9d9" : "#3c3c40"}] -font {Helvetica 8} }
    }
    # The right panel: histogram and sliders.
    $c create rectangle 920 44 1280 720 -fill #202023 -outline ""
    $c create rectangle 944 66 1254 184 -fill #161618 -outline ""
    for {set i 1} {$i < 4} {incr i} { $c create line [expr {944 + $i * 77.5}] 66 [expr {944 + $i * 77.5}] 184 -fill #26262a -tags histgrid }
    $c create text 946 198 -anchor w -text "ISO 200   24 mm   f/8   1/250 s" -fill #8c8c92 -font {Helvetica 9}
    $c create text 936 234 -anchor w -text "Basic" -fill #e8e8e8 -font {Helvetica 12 bold}
    $c create line 936 248 1266 248 -fill #333338
    set ::pho(sl) {}
    set y 280
    foreach {name lo hi v0 v1 fmt} {
        Exposure -2.0 2.0 0.0 0.45 "%+.2f"
        Contrast -100 100 0 26 "%+.0f"
        Temp 2000 9000 5200 6350 "%.0f K"
        Saturation -100 100 0 22 "%+.0f"
        Vignette -100 100 0 -38 "%+.0f"
    } {
        set i [llength $::pho(sl)]
        $c create text 940 $y -anchor w -text $name -fill #c8c8ce -font {Helvetica 11}
        $c create text 1262 $y -anchor e -text [format $fmt $v0] -fill #e8e8e8 -font {Helvetica 11 bold} -tags val$i
        if {$name eq "Temp"} {
            hgrad $c 940 [expr {$y + 21}] 1262 [expr {$y + 25}] #3d6fd6 #e8a73a 6
        } else {
            $c create rectangle 940 [expr {$y + 21}] 1262 [expr {$y + 25}] -fill #3a3a40 -outline ""
        }
        $c create line 1101 [expr {$y + 17}] 1101 [expr {$y + 29}] -fill #55555c
        $c create oval 0 0 1 1 -fill #f2f2f2 -outline #111 -tags knob$i
        lappend ::pho(sl) [list $lo $hi $v0 $v1 $fmt $y]
        set ::pho(v$i) $v0
        incr y 58
    }
    foreach t {"Highlights" "Shadows" "Clarity"} {
        $c create text 940 $y -anchor w -text $t -fill #77777c -font {Helvetica 11}
        $c create rectangle 940 [expr {$y + 21}] 1262 [expr {$y + 25}] -fill #303035 -outline ""
        $c create oval 1095 [expr {$y + 17}] 1107 [expr {$y + 29}] -fill #9a9aa0 -outline ""
        incr y 46
    }
    set i 0
    foreach el $::pho(els) { set ::pho(st,$i) -1; incr i }
    photoSplit $c $X1
    photoRecolor $c
    $c raise crop; $c raise splitline; $c raise splitknob; $c raise splitl; $c raise splitr; $c raise lblB; $c raise lblA
    set ::pho(dirty) 0; set ::pho(last) 0
    photoAnim $c [clock milliseconds]
}
proc photoAnim {c t0} {
    set t [expr {[clock milliseconds] - $t0}]
    # Shutter: a white flash over the photo that closes in to the frame.
    if {$t >= 100 && $t < 520} {
        set u [expr {($t - 100) / 420.0}]
        $c delete flash
        set in [expr {4 + 60 * (1 - $u)}]
        if {$u < 0.12} {
            $c create rectangle $::phoX0 $::phoY0 $::phoX1 $::phoY1 -fill white -outline "" -tags flash
        } else {
            $c create rectangle [expr {$::phoX0 + $in / 2}] [expr {$::phoY0 + $in / 2}] [expr {$::phoX1 - $in / 2}] [expr {$::phoY1 - $in / 2}] -outline [mix #ffffff #1b1b1d [ease $u]] -width $in -tags flash
        }
    } elseif {$t >= 520} { $c delete flash }
    # Sliders: each eases to its new value at its tick.
    set i 0
    foreach sl $::pho(sl) tk {900 1300 1700 2100 2500} {
        lassign $sl lo hi v0 v1 fmt y
        set v [expr {$v0 + ($v1 - $v0) * [ease [seg $t $tk [expr {$tk + 300}]]]}]
        if {$v != $::pho(v$i)} { set ::pho(v$i) $v; set ::pho(dirty) 1 }
        set kx [expr {940 + 322 * ($v - $lo) / double($hi - $lo)}]
        set grow [expr {$t >= $tk && $t < $tk + 360 ? 2 : 0}]
        $c coords knob$i [expr {$kx - 7 - $grow}] [expr {$y + 16 - $grow}] [expr {$kx + 7 + $grow}] [expr {$y + 30 + $grow}]
        $c itemconfigure val$i -text [format $fmt $v] -fill [expr {$grow ? "#f5b642" : "#e8e8e8"}]
        incr i
    }
    if {$::pho(dirty) && $t - $::pho(last) >= 60} {
        photoRecolor $c
        set ::pho(dirty) 0; set ::pho(last) $t
    }
    # The split sweeps in from the right and settles left of center.
    set s [expr {$::phoX1 - 0.62 * ($::phoX1 - $::phoX0) * [ease [seg $t 450 2700]]}]
    if {$t > 2700} { set s [expr {$s + 10 * sin(($t - 2700) * 0.004)}] }
    photoSplit $c $s
    later 16 [list photoAnim $c $t0]
}
