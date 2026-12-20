# The art of the home screen: each built-in program has a drawn icon, an
# object with soft light and shade, in the warm tones of the deck. Each
# icon is a function of a point of the unit square that paints layers
# over the pixel (over), each with its coverage from a signed distance
# (cov). The picture is a photo with a faint grain of hex dots, and it
# is transparent outside the object, so the smoke shows around it. A
# program with no drawing of its own gets a cartridge with a label of
# its color. A photo is made once for each name and size.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::art {
    variable R 0 G 0 B 0 A 0 W 0.01 N 128 tint #8a5cf6
    variable C
    variable cache {}
    variable queue {}
    # The built-in kinds, and the folder of their pictures, which a start
    # scales to each size (`zig build workshop-art` draws them): the folder
    # art of the Workshop, as a bundle for the Pi has it, else
    # share/ztk/workshop/art next to the ztk program. With none, they are
    # drawn. A bundle with no host folder cannot look at the folder next
    # to the program: that check fails, and the pictures are drawn.
    variable kinds {notes pong sky bit settings clock paint music}
    variable masters ""
    foreach d [list [file join [file dirname [file dirname [file normalize [info script]]]] art] \
            [file join [file dirname [file dirname [info nameofexecutable]]] share ztk workshop art]] {
        if {![catch {file exists [file join $d bit.png]} ok] && $ok} { set masters $d; break }
    }
    unset -nocomplain d ok
    variable master {}
}

proc ::workshop::art::cl {v} {expr {$v<0?0.0:($v>1?1.0:$v)}}
proc ::workshop::art::sm {e0 e1 x} {set t [cl [expr {($x-$e0)/double($e1-$e0)}]]; expr {$t*$t*(3-2*$t)}}
proc ::workshop::art::hex {c} {scan $c #%2x%2x%2x r g b; list [expr {$r/255.0}] [expr {$g/255.0}] [expr {$b/255.0}]}
proc ::workshop::art::mixc {a b t} {lmap p $a q $b {expr {$p+($q-$p)*$t}}}
proc ::workshop::art::shade {c k} {lmap p $c {expr {min(1.0,$p*$k)}}}
# canvas state per pixel: ::workshop::art::R ::workshop::art::G ::workshop::art::B ::workshop::art::A ; over composites color c (rgb list) with coverage a
proc ::workshop::art::over {c a} {if {$a<=0} return; lassign $c r g b
    set na [expr {$a+$::workshop::art::A*(1-$a)}]
    if {$na<=0} return
    set ::workshop::art::R [expr {($r*$a+$::workshop::art::R*$::workshop::art::A*(1-$a))/$na}]; set ::workshop::art::G [expr {($g*$a+$::workshop::art::G*$::workshop::art::A*(1-$a))/$na}]; set ::workshop::art::B [expr {($b*$a+$::workshop::art::B*$::workshop::art::A*(1-$a))/$na}]; set ::workshop::art::A $na}
# signed distances (in units of the icon, 0..1), coverage with antialias width W
proc ::workshop::art::cov {d} {cl [expr {0.5-$d/$::workshop::art::W}]}
proc ::workshop::art::dcircle {x y cx cy r} {expr {hypot($x-$cx,$y-$cy)-$r}}
proc ::workshop::art::dbox {x y cx cy hw hh {r 0}} {set qx [expr {abs($x-$cx)-$hw+$r}]; set qy [expr {abs($y-$cy)-$hh+$r}]
    expr {hypot(max($qx,0),max($qy,0))+min(max($qx,$qy),0)-$r}}
proc ::workshop::art::dseg {x y ax ay bx by} {set vx [expr {$bx-$ax}]; set vy [expr {$by-$ay}]
    set t [cl [expr {(($x-$ax)*$vx+($y-$ay)*$vy)/($vx*$vx+$vy*$vy)}]]; expr {hypot($x-$ax-$t*$vx,$y-$ay-$t*$vy)}}
proc ::workshop::art::rot {x y cx cy a} {set c [expr {cos($a)}]; set s [expr {sin($a)}]; list [expr {$cx+($x-$cx)*$c+($y-$cy)*$s}] [expr {$cy-($x-$cx)*$s+($y-$cy)*$c}]}
proc ::workshop::art::h2 {i j} {set v [expr {sin($i*12.9898+$j*78.233)*43758.5453}]; expr {$v-floor($v)}}
proc ::workshop::art::vn {x y} {set i [expr {int(floor($x))}]; set j [expr {int(floor($y))}]; set fx [expr {$x-$i}]; set fy [expr {$y-$j}]
    set u [expr {$fx*$fx*(3-2*$fx)}]; set v [expr {$fy*$fy*(3-2*$fy)}]
    set a [h2 $i $j]; set b [h2 [expr {$i+1}] $j]; set c [h2 $i [expr {$j+1}]]; set d [h2 [expr {$i+1}] [expr {$j+1}]]
    expr {$a+($b-$a)*$u+($c-$a)*$v+($a-$b-$c+$d)*$u*$v}}
proc ::workshop::art::fbm {x y} {expr {0.5*[vn $x $y]+0.25*[vn [expr {$x*2.1+5}] [expr {$y*2.1+3}]]+0.125*[vn [expr {$x*4.3+9}] [expr {$y*4.3+1}]]}}
proc ::workshop::art::shadow {d} {over {0.06 0.04 0.03} [expr {0.45*[sm 0.06 -0.02 $d]}]}

set ::workshop::art::C(cream) [::workshop::art::hex #fbecc8]; set ::workshop::art::C(red) [::workshop::art::hex #e5533d]; set ::workshop::art::C(orange) [::workshop::art::hex #f08a2c]; set ::workshop::art::C(yellow) [::workshop::art::hex #f2c230]
set ::workshop::art::C(green) [::workshop::art::hex #3fa34d]; set ::workshop::art::C(blue) [::workshop::art::hex #3d7fd6]; set ::workshop::art::C(ink) [::workshop::art::hex #2a211b]; set ::workshop::art::C(brown) [::workshop::art::hex #7a4a2a]; set ::workshop::art::C(steel) [::workshop::art::hex #c9c3b8]

proc ::workshop::art::i_notes {x y} {
    lassign [rot $x $y 0.5 0.52 -0.10] u v
    shadow [dbox [expr {$u-0.03}] [expr {$v-0.04}] 0.5 0.53 0.30 0.37 0.02]
    set d [dbox $u $v 0.5 0.53 0.30 0.37 0.02]
    set paper [mixc $::workshop::art::C(cream) [shade $::workshop::art::C(cream) 0.86] [expr {$v*0.8}]]
    over $paper [cov $d]
    if {$d<0} {
        foreach ly {0.36 0.47 0.58 0.69} c {red orange green blue} w {0.40 0.46 0.34 0.24} {
            set yy [expr {$ly+0.012*sin($u*60+$ly*9)}]
            if {$u>0.30 && $u<0.30+$w} {over $::workshop::art::C($c) [cov [expr {abs($v-$yy)-0.016}]]}
        }
        over [hex #e58f80] [cov [expr {abs($u-0.27)-0.004}]]
    }
    for {set k 0} {$k<6} {incr k} {set rx [expr {0.27+$k*0.092}]
        over $::workshop::art::C(ink) [cov [dcircle $u $v $rx 0.21 0.018]]
        set dr [expr {abs([dcircle $u $v $rx 0.17 0.038])-0.010}]
        if {$v<0.19} {over [mixc $::workshop::art::C(steel) {1 1 1} [expr {0.6*(0.19-$v)/0.05}]] [cov $dr]}}
    # pencil
    lassign [rot $x $y 0.68 0.72 0.75] p q
    set dq [expr {$q-0.72}]
    shadow [dbox [expr {$p+0.02}] [expr {$q-0.03}] 0.69 0.72 0.30 0.055]
    set body [dbox $p $q 0.74 0.72 0.24 0.052]
    set fac [expr {$dq<-0.017 ? 1.12 : ($dq>0.017 ? 0.82 : 1.0)}]
    over [shade $::workshop::art::C(yellow) $fac] [cov $body]
    over [shade $::workshop::art::C(steel) [expr {0.9+0.2*sin($p*120)}]] [cov [dbox $p $q 0.93 0.72 0.03 0.054]]
    over [shade [hex #f48ba3] [expr {1.05-3*abs($dq)}]] [cov [dbox $p $q 0.99 0.72 0.035 0.052 0.02]]
    set tip [expr {max(abs($dq)-0.052*($p-0.38)/0.12, 0.38-$p, $p-0.505)}]
    over [hex #e2b07a] [cov $tip]
    over $::workshop::art::C(ink) [cov [expr {max(abs($dq)-0.052*($p-0.38)/0.12, 0.38-$p, $p-0.425)}]]
}
proc ::workshop::art::i_pong {x y} {
    shadow [dbox [expr {$x-0.02}] [expr {$y-0.04}] 0.5 0.5 0.40 0.34 0.06]
    set body [dbox $x $y 0.5 0.5 0.40 0.34 0.06]
    set wood [expr {0.85+0.12*sin($y*90+3*[vn [expr {$x*8}] [expr {$y*3}]])}]
    over [shade $::workshop::art::C(brown) $wood] [cov $body]
    over [shade $::workshop::art::C(brown) 1.35] [cov [expr {abs($y-0.18)-0.008+max($body+0.01,0)*10}]]
    set scr [dbox $x $y 0.44 0.5 0.29 0.25 0.07]
    set ex [expr {($x-0.44)/0.29}]; set ey [expr {($y-0.5)/0.25}]
    set vig [expr {1-0.55*($ex*$ex+$ey*$ey)/2}]
    set glow [hex #1c140c]
    set amber [hex #ffb547]
    set g 0.0
    set g [expr {max($g,[cov [dbox $x $y 0.24 0.56 0.026 0.09]])}]
    set g [expr {max($g,[cov [dbox $x $y 0.64 0.42 0.026 0.09]])}]
    set g [expr {max($g,[cov [dcircle $x $y 0.50 0.46 0.034]])}]
    for {set i 1} {$i<6} {incr i} {set g [expr {max($g,0.7*(1-$i/6.0)*[cov [dcircle $x $y [expr {0.50-$i*0.04}] [expr {0.46+$i*0.016}] 0.018]])}]}
    if {abs($x-0.44)<0.004 && int($y*40)%2} {set g [expr {max($g,0.45)}]}
    set halo [expr {0.35*exp(-hypot($x-0.5,$y-0.46)/0.05)+0.2*exp(-abs($x-0.24)/0.03)*($y>0.46&&$y<0.66)+0.2*exp(-abs($x-0.64)/0.03)*($y>0.32&&$y<0.52)}]
    set lum [expr {max($g,$halo)*(int($y*$::workshop::art::N)%3==0 ? 0.7 : 1.0)}]
    set col [mixc [shade $glow $vig] $amber $lum]
    over [shade [hex #0d0a07] 1] [cov [expr {$scr-0.012}]]
    over $col [cov $scr]
    if {$scr<0} {over {1 1 1} [expr {0.10*[sm 0.08 0.0 [dcircle $x $y 0.34 0.36 0.06]]}]}
    foreach ky {0.38 0.52} {over [hex #d8c6a0] [cov [dcircle $x $y 0.82 $ky 0.035]]; over [shade [hex #d8c6a0] 0.6] [cov [expr {[dcircle $x $y 0.82 $ky 0.035]+0.022}]]}
    for {set k 0} {$k<4} {incr k} {over [shade $::workshop::art::C(brown) 0.55] [cov [dbox $x $y 0.82 [expr {0.64+$k*0.035}] 0.045 0.006]]}
}
proc ::workshop::art::i_sky {x y} {
    shadow [dcircle [expr {$x-0.02}] [expr {$y-0.04}] 0.5 0.5 0.42]
    set dc [dcircle $x $y 0.5 0.5 0.42]
    if {$dc<0.02} {
        set sky [mixc [hex #241a3c] [hex #a4486a] [sm 0.2 0.85 $y]]
        set mw [expr {exp(-pow(($y-0.9+0.8*$x)/0.12,2))*[fbm [expr {$x*7}] [expr {$y*7}]]}]
        set sky [mixc $sky [hex #e8b4c8] [expr {0.5*$mw}]]
        over $sky [cov $dc]
        if {[h2 [expr {int($x*60)}] [expr {int($y*60)}]]>0.985 && $y<0.6} {over [hex #fff3c4] [expr {0.9*[cov $dc]}]}
        # moon
        set dm [dcircle $x $y 0.62 0.36 0.15]
        set lit [cl [expr {0.6+2.5*(($x-0.62)*0.6-($y-0.36)*0.8)}]]
        set mc [mixc [hex #c98a4a] [hex #fff0c8] $lit]
        foreach {cx cy r} {0.57 0.31 0.035 0.67 0.42 0.045 0.66 0.29 0.02 0.55 0.43 0.025} {if {[dcircle $x $y $cx $cy $r]<0} {set mc [shade $mc 0.82]}}
        over [hex #ffe2a0] [expr {0.35*[sm 0.08 0 $dm]*[cov $dc]}]
        over $mc [cov $dm]
        foreach {sx sy s} {0.28 0.28 0.035 0.38 0.18 0.022 0.80 0.62 0.02} {
            set sd [expr {min(max(abs($x-$sx)*5,abs($y-$sy)),max(abs($x-$sx),abs($y-$sy)*5))-$s}]
            over [hex #fff3c4] [cov $sd]}
        # mountains
        set m1 [expr {0.70-0.16*abs(sin($x*5.5+0.4))-0.03*sin($x*23)}]
        set m2 [expr {0.82-0.08*abs(sin($x*7+2))}]
        over [hex #3a2b5a] [expr {[cov [expr {($m1-$y)}]]*[cov $dc]}]
        if {$y>$m1 && $y<$m1+0.04} {over [hex #f3e6f0] [expr {0.8*[cov $dc]*($y<$m1+0.03-0.02*sin($x*40))}]}
        over [hex #1b2a3a] [expr {[cov [expr {($m2-$y)}]]*[cov $dc]}]
        for {set k 0} {$k<14} {incr k} {set tx [expr {0.1+$k*0.06+0.02*sin($k*7)}]
            set th [expr {0.06+0.03*[h2 $k 3]}]
            set dt [expr {max(abs($x-$tx)-0.022*($y-(0.86-$th))/$th, (0.86-$th)-$y)}]
            over [hex #0f1a14] [expr {[cov $dt]*[cov $dc]}]}
        over [hex #0f1a14] [expr {[cov [expr {0.86-$y}]]*[cov $dc]}]
    }
    over [hex #fbecc8] [expr {[cov [expr {abs($dc)-0.012}]]}]
}
proc ::workshop::art::i_bit {x y} {
    set dx [expr {$x-0.5}]; set dy [expr {$y-0.5}]; set d [expr {hypot($dx,$dy)}]
    set wx [expr {$x*4+1.8*[fbm [expr {$x*2.5}] [expr {$y*2.5-0.6}]]}]
    set wy [expr {$y*4+1.8*[fbm [expr {$x*2.5+4}] [expr {$y*2.5+2}]]}]
    set n [fbm $wx $wy]
    set n2 [fbm [expr {$wx*2.2+3}] [expr {$wy*2.2+1}]]
    set body [sm 0.47 0.2 $d]
    set t [expr {$body*[sm 0.18 0.5 [expr {$n*0.75+$n2*0.35}]]}]
    # soft inner glow behind the wave
    over [hex #ff8a3a] [expr {0.35*[sm 0.3 0.0 $d]}]
    set warm [mixc [hex #ff7a45] [hex #ffd18a] [cl [expr {$n2*1.4-0.2}]]]
    set cool [mixc [hex #3d7fd6] [hex #3fa34d] [cl [expr {$n*1.5-0.3}]]]
    set c [mixc $warm $cool [sm 0.55 0.8 [expr {$y+0.25*$n}]]]
    over [shade $c [expr {0.8+0.5*$n2}]] [expr {min(1.0,1.15*$t)}]
    set nodes {0.30 0.32 0.50 0.20 0.70 0.30 0.74 0.62 0.52 0.76 0.29 0.64}
    for {set k 0} {$k<6} {incr k} {set j [expr {($k+2)%6}]
        set ax [lindex $nodes [expr {2*$k}]]; set ay [lindex $nodes [expr {2*$k+1}]]; set bx [lindex $nodes [expr {2*$j}]]; set by [lindex $nodes [expr {2*$j+1}]]
        over [hex #ffe2b0] [expr {0.28*[cov [expr {[dseg $x $y $ax $ay $bx $by]-0.003}]]}]
        over [hex #ffb35c] [expr {0.5*[sm 0.05 0.0 [dcircle $x $y $ax $ay 0.0]]}]
        over [hex #fff1cf] [cov [dcircle $x $y $ax $ay 0.014]]}
    if {abs($dx)<0.3} {
        set h [expr {0.15*abs(sin($dx*26))*exp(-$dx*$dx/0.018)+0.015}]
        set bar [expr {abs(fmod($dx+1,0.036)-0.018)-0.0085}]
        set on [expr {[cov $bar]*[cov [expr {abs($dy)-$h}]]}]
        over [hex #ffcf8a] [expr {0.45*[sm 0.03 0.0 [expr {abs($dy)-$h}]]*($bar<0.004)}]
        over [hex #fff6e2] $on}
}
proc ::workshop::art::i_settings {x y} {
    shadow [dcircle [expr {$x-0.02}] [expr {$y-0.04}] 0.5 0.5 0.36]
    set a [expr {atan2($y-0.5,$x-0.5)}]; set r [expr {hypot($x-0.5,$y-0.5)}]
    set tooth [expr {0.30+0.08*[sm -0.2 0.2 [expr {cos($a*10)}]]}]
    set d [expr {$r-$tooth}]
    set lit [expr {0.85+0.35*(-($x-0.5)-($y-0.5))}]
    set brass [mixc [hex #b0782e] [hex #f2c86a] [cl [expr {$lit-0.4+0.2*sin($r*80)}]]]
    over $brass [cov $d]
    over [shade $brass 0.7] [cov [expr {abs($r-0.22)-0.012}]]
    over [hex #1b1511] [expr {[cov [expr {0.11-$r}]]*0}]
    set hole [expr {$r-0.10}]
    over [shade $brass 0.5] [cov [expr {$hole-0.015}]]
    set ::workshop::art::A [expr {$::workshop::art::A*(1-[cov $hole])}]
    # small gear
    set x2 [expr {$x-0.78}]; set y2 [expr {$y-0.78}]; set a2 [expr {atan2($y2,$x2)+0.3}]; set r2 [expr {hypot($x2,$y2)}]
    set d2 [expr {$r2-(0.13+0.04*[sm -0.2 0.2 [expr {cos($a2*7)}]])}]
    over [mixc [hex #6b6f78] [hex #d8dde6] [cl [expr {0.6-($x2+$y2)*3}]]] [cov $d2]
    over [hex #3a3d44] [cov [expr {$r2-0.04}]]
}
proc ::workshop::art::i_clock {x y} {
    shadow [dcircle [expr {$x-0.02}] [expr {$y-0.04}] 0.5 0.55 0.33]
    foreach bx {0.27 0.73} {set db [dcircle $x $y $bx 0.22 0.12]; set db [expr {max($db, ($y-0.24))}]
        over [mixc $::workshop::art::C(red) [hex #ff9a80] [cl [expr {0.5-($x-$bx)*4-($y-0.2)*4}]]] [cov $db]}
    over [shade $::workshop::art::C(steel) 0.8] [cov [expr {max([dseg $x $y 0.5 0.1 0.5 0.22]-0.02,0)}]]
    foreach lx {0.3 0.7} {over $::workshop::art::C(ink) [cov [expr {[dseg $x $y $lx 0.8 [expr {$lx+($lx-0.5)*0.4}] 0.92]-0.022}]]}
    set dr [dcircle $x $y 0.5 0.55 0.33]
    over [mixc $::workshop::art::C(red) [shade $::workshop::art::C(red) 0.7] [cl [expr {($x+$y-0.8)*1.2}]]] [cov $dr]
    set df [dcircle $x $y 0.5 0.55 0.26]
    over [mixc $::workshop::art::C(cream) [shade $::workshop::art::C(cream) 0.85] [cl [expr {($y-0.3)*1.5}]]] [cov $df]
    for {set k 0} {$k<12} {incr k} {set ta [expr {$k*0.5236}]
        set tx [expr {0.5+0.22*cos($ta)}]; set ty [expr {0.55+0.22*sin($ta)}]
        over $::workshop::art::C(ink) [cov [dcircle $x $y $tx $ty [expr {$k%3==0 ? 0.016 : 0.008}]]]}
    over $::workshop::art::C(ink) [cov [expr {[dseg $x $y 0.5 0.55 0.5 0.39]-0.016}]]
    over $::workshop::art::C(ink) [cov [expr {[dseg $x $y 0.5 0.55 0.63 0.62]-0.013}]]
    over $::workshop::art::C(red) [cov [expr {[dseg $x $y 0.5 0.55 0.36 0.70]-0.005}]]
    over $::workshop::art::C(ink) [cov [dcircle $x $y 0.5 0.55 0.025]]
    over {1 1 1} [expr {0.25*[cov [dcircle $x $y 0.40 0.42 0.06]]*[cov $df]}]
}
proc ::workshop::art::i_paint {x y} {
    shadow [expr {[dcircle [expr {$x-0.02}] [expr {$y-0.04}] 0.48 0.52 0.36]}]
    set dp [dcircle $x $y 0.48 0.52 0.36]
    set dp [expr {max($dp, -[dcircle $x $y 0.80 0.70 0.12])}]
    set wood [expr {0.9+0.1*sin(($x*0.6+$y)*60+4*[vn [expr {$x*6}] [expr {$y*6}]])}]
    over [shade [hex #e2b578] $wood] [cov $dp]
    over [shade [hex #e2b578] 0.6] [expr {[cov [dcircle $x $y 0.36 0.66 0.05]]*[cov $dp]}]
    foreach {cx cy c} {0.30 0.40 red 0.44 0.27 orange 0.60 0.28 yellow 0.70 0.42 green 0.50 0.50 blue} {
        set d [dcircle $x $y $cx $cy [expr {0.065+0.01*sin(atan2($y-$cy,$x-$cx)*4)}]]
        over [mixc $::workshop::art::C($c) {1 1 1} [expr {0.4*[cov [dcircle $x $y [expr {$cx-0.02}] [expr {$cy-0.02}] 0.02]]}]] [cov $d]}
    # brush
    lassign [rot $x $y 0.6 0.7 -0.8] p q
    over [hex #2a211b] [cov [dbox $p $q 0.78 0.7 0.18 0.022 0.02]]
    over $::workshop::art::C(steel) [cov [dbox $p $q 0.56 0.7 0.05 0.03]]
    over $::workshop::art::C(blue) [cov [expr {max(abs($q-0.7)-0.03*($p-0.36)/0.15,0.36-$p,$p-0.51)}]]
}
proc ::workshop::art::i_music {x y} {
    shadow [dbox [expr {$x-0.02}] [expr {$y-0.04}] 0.5 0.5 0.42 0.27 0.03]
    set body [dbox $x $y 0.5 0.5 0.42 0.27 0.03]
    over [mixc [hex #2b2622] [hex #4a423a] [cl [expr {0.7-$y}]]] [cov $body]
    set lab [dbox $x $y 0.5 0.43 0.34 0.15 0.02]
    over $::workshop::art::C(cream) [cov $lab]
    foreach {ly c} {0.32 red 0.355 orange 0.39 yellow} {over $::workshop::art::C($c) [expr {[cov [expr {abs($y-$ly)-0.012}]]*[cov $lab]}]}
    over [hex #2b2622] [cov [dbox $x $y 0.5 0.47 0.2 0.05 0.05]]
    foreach rx {0.39 0.61} {over [hex #6b4a2e] [cov [dcircle $x $y $rx 0.47 [expr {$rx<0.5 ? 0.045 : 0.035}]]]
        over $::workshop::art::C(cream) [cov [dcircle $x $y $rx 0.47 0.022]]
        for {set k 0} {$k<6} {incr k} {set ta [expr {$k*1.047}]; over [hex #2b2622] [cov [dcircle $x $y [expr {$rx+0.016*cos($ta)}] [expr {0.47+0.016*sin($ta)}] 0.005]]}}
    set tb [dbox $x $y 0.5 0.70 0.26 0.07]
    set tb [expr {max($tb, abs($x-0.5)-0.26+($y-0.63)*0.8)}]
    over [hex #3a332c] [cov $tb]
    foreach hx {0.36 0.64} {over [hex #1a1612] [cov [dcircle $x $y $hx 0.71 0.018]]}
    foreach {sx sy} {0.12 0.27 0.88 0.27 0.12 0.73 0.88 0.73} {over $::workshop::art::C(steel) [cov [dcircle $x $y $sx $sy 0.012]]}
}
proc ::workshop::art::i_cart {x y} {
    set tint [hex $::workshop::art::tint]
    shadow [dbox [expr {$x-0.02}] [expr {$y-0.04}] 0.5 0.52 0.33 0.40 0.03]
    set d [dbox $x $y 0.5 0.52 0.33 0.40 0.03]
    set d [expr {max($d, -[dbox $x $y 0.5 0.12 0.26 0.04])}]
    over [mixc [hex #3a3430] [hex #5a524a] [cl [expr {0.9-$y}]]] [cov $d]
    for {set k 0} {$k<5} {incr k} {over [hex #2a2521] [cov [dbox $x $y 0.5 [expr {0.20+$k*0.035}] 0.24 0.006]]}
    set lab [dbox $x $y 0.5 0.60 0.25 0.22 0.02]
    over [hex #fbecc8] [cov $lab]
    over $tint [expr {[cov [dbox $x $y 0.5 0.53 0.25 0.11]]*[cov $lab]}]
    foreach {ly c} {0.69 red 0.725 orange 0.76 yellow} {over $::workshop::art::C($c) [expr {[cov [expr {abs($y-$ly)-0.01}]]*[cov $lab]}]}
    over [shade $tint 1.4] [expr {[cov [dcircle $x $y 0.5 0.53 0.06]]*0.9}]
    over [shade $tint 0.6] [cov [expr {abs([dcircle $x $y 0.5 0.53 0.06])-0.008}]]
}

# The kind of art for a program: from words in its title, or cart.
proc ::workshop::art::kind {title} {
    set t [string tolower $title]
    foreach {k words} {notes {note memo journal diary todo list} pong {pong tennis paddle arcade} sky {sky star night moon space astro}
        clock {clock timer alarm watch time} paint {paint draw sketch art color} music {music song tune beat synth piano}} {
        foreach w $words { if {[string first $w $t] >= 0} { return $k } }
    }
    return cart
}

# A photo of the art of KIND at SIZE pixels; TINT colors a cartridge.
proc ::workshop::art::image {kind size {tint #8a5cf6}} {
    variable cache
    set size [expr {max(16, int($size))}]
    set key $kind/$size/$tint
    if {[dict exists $cache $key]} { return [dict get $cache $key] }
    # A built-in kind: its picture of the art folder, scaled (Step).
    variable kinds; variable masters
    if {$kind in $kinds && $masters ne "" && [file exists [file join $masters $kind.png]]} {
        set img [::image create photo -width $size -height $size]
        dict set cache $key $img
        variable queue
        lappend queue [list $img master $size $tint 0 [file join $masters $kind.png] 0]
        if {[llength $queue] == 1} { after idle {after 0 ::workshop::art::Step} }
        return $img
    }
    # A photo made before is in the folder of the store.
    set file ""
    if {[info exists ::workshop::store::dir] && $::workshop::store::dir ne ""} {
        set file [file join $::workshop::store::dir art v1-$kind-$size-[string trimleft $tint #].png]
        if {[file exists $file]} {
            set img [::image create photo -width $size -height $size]
            dict set cache $key $img
            variable queue
            lappend queue [list $img read $size $tint 0 $file 0]
            if {[llength $queue] == 1} { after idle {after 0 ::workshop::art::Step} }
            return $img
        }
    }
    # A new picture draws a few rows at a time from the event loop (Step),
    # so no frame waits for it: the photo shows empty until its rows come.
    set img [::image create photo -width $size -height $size]
    dict set cache $key $img
    variable queue
    lappend queue [list $img $kind $size $tint 0 $file]
    if {[llength $queue] == 1} { after idle {after 0 ::workshop::art::Step} }
    return $img
}

# Draws pixels of the first picture of the queue for about 6 ms, puts
# them in its photo, and comes back from the event loop for the rest.
proc ::workshop::art::Step {} {
    variable queue
    if {![llength $queue]} return
    lassign [lindex $queue 0] img kind size tint j0 file i0
    if {$i0 eq ""} { set i0 0 }
    if {[catch {$img cget -width}]} {
        set queue [lrange $queue 1 end]
        if {[llength $queue]} { after idle {after 0 ::workshop::art::Step} }
        return
    }
    if {$kind eq "master"} {
        # One step loads the picture of the folder, the next one scales it.
        variable master
        if {![dict exists $master $file]} {
            if {[catch {::image create photo -file $file} m]} {
                lset queue 0 1 [file rootname [file tail $file]]
                lset queue 0 5 ""
                after idle {after 0 ::workshop::art::Step}
                return
            }
            dict set master $file $m
        } else {
            ztk::photo resize [dict get $master $file] $img $size $size -filter smooth
            set queue [lrange $queue 1 end]
            # The big pictures stay only while a size of them is queued.
            if {![llength [lsearch -all -exact -index 5 $queue $file]]} {
                ::image delete [dict get $master $file]
                dict unset master $file
            }
        }
        if {[llength $queue]} { after idle {after 0 ::workshop::art::Step} }
        return
    }
    if {$kind eq "read"} {
        # A picture of the store: one file in a slice. A bad file draws again.
        if {[catch {$img read $file -format png}]} {
            lset queue 0 1 [lindex [split [file rootname [file tail $file]] -] 1]
            lset queue 0 5 $file
        } else {
            set queue [lrange $queue 1 end]
            if {[llength $queue]} { after idle {after 0 ::workshop::art::Step} }
            return
        }
    }
    if {$kind eq "write"} {
        catch { file mkdir [file dirname $file]; $img write $file -format png }
        set queue [lrange $queue 1 end]
        if {[llength $queue]} { after idle {after 0 ::workshop::art::Step} }
        return
    }
    variable W [expr {1.6 / $size}]
    variable N $size
    set ::workshop::art::tint $tint
    variable R; variable G; variable B; variable A
    set pitch [expr {max(2.2, $size / 44.0)}]
    set end [expr {[clock milliseconds] + 6}]
    set j $j0
    set i $i0
    set row {}
    while {$j < $size} {
        set R 0; set G 0; set B 0; set A 0
        i_$kind [expr {($i + 0.5) / $size}] [expr {($j + 0.5) / $size}]
        if {$A <= 0.004} {
            lappend row #00000000
        } else {
            set rr [expr {int($j / ($pitch * 0.866))}]
            set gx [expr {fmod($i + ($rr % 2) * $pitch / 2, $pitch) - $pitch / 2}]
            set gy [expr {fmod($j, $pitch * 0.866) - $pitch * 0.433}]
            set k [expr {0.90 + 0.10 * [sm 0.5 0.25 [expr {hypot($gx, $gy) / $pitch}]]}]
            lappend row [format #%02x%02x%02x%02x [expr {int(255 * min(1.0, $R * $k + 0.02))}] \
                [expr {int(255 * min(1.0, $G * $k + 0.005))}] [expr {int(255 * min(1.0, $B * $k * 0.96))}] [expr {int(255 * min(1.0, $A))}]]
        }
        incr i
        # A whole row, or the end of the time: the pixels go in the photo.
        if {$i == $size || [clock milliseconds] >= $end} {
            $img put [list $row] -to [expr {$i - [llength $row]}] $j
            set row {}
            if {$i == $size} { set i 0; incr j }
            if {[clock milliseconds] >= $end} break
        }
    }
    if {$j < $size} {
        lset queue 0 [list $img $kind $size $tint $j $file $i]
    } else {
        # The write to the store is a slice of its own.
        set queue [lrange $queue 1 end]
        if {$file ne ""} { lappend queue [list $img write $size $tint 0 $file 0] }
    }
    if {[llength $queue]} { after idle {after 0 ::workshop::art::Step} }
}
