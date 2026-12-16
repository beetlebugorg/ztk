# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: Home: a Raspberry Pi touchscreen. A concept mock-up: it looks like an app and only
# plays a demo.

proc scenePi {} {
    set c [stage #1c1410]
    for {set k 0} {$k < 720} {incr k 6} { $c create rectangle 0 $k 1280 [expr {$k+6}] -fill [hsv [expr {0.07 + $k/20000.0}] 0.55 [expr {0.22 + $k/1800.0}]] -outline "" }
    # The board under the screen: a green PCB with the 40-pin header.
    $c create rectangle 230 560 1050 700 -fill #0f5c2e -outline #0a3d1f -width 3
    $c create text 250 680 -anchor w -text "Raspberry Pi 5" -fill #e8f5e9 -font {Helvetica 13 bold}
    for {set i 0} {$i < 20} {incr i} {
        foreach row {0 1} {
            set x [expr {420 + $i * 28}]; set y [expr {590 + $row * 28}]
            $c create rectangle [expr {$x-9}] [expr {$y-9}] [expr {$x+9}] [expr {$y+9}] -fill #222 -outline ""
            $c create oval [expr {$x-5}] [expr {$y-5}] [expr {$x+5}] [expr {$y+5}] -fill #c9a227 -outline "" -tags pin[expr {$i*2+$row}]
        }
    }
    $c create oval 1000 600 1016 616 -fill #333 -outline "" -tags pwr
    # The 7-inch display: 800 by 480, in its black frame.
    $c create rectangle 220 30 1060 550 -fill #0b0b0b -outline "#2a2a2a" -width 3
    $c create rectangle 240 50 1040 530 -fill #f6f3ee -outline ""
    $c create rectangle 240 50 1040 104 -fill #c51a4a -outline ""
    $c create text 262 77 -anchor w -text "Pi Home" -fill white -font {Helvetica 20 bold}
    $c create text 1020 77 -anchor e -text "19:42" -fill white -font {Helvetica 16 bold} -tags clock
    foreach {room x y} {"Living room" 262 122 "Kitchen" 452 122 "Bedroom" 262 302 "Garden" 452 302} {
        set rk [string map {{ } _} $room]
        $c create rectangle $x $y [expr {$x+176}] [expr {$y+166}] -fill white -outline "#e6e0d8" -tags card$rk
        $c create oval [expr {$x+20}] [expr {$y+20}] [expr {$x+64}] [expr {$y+64}] -fill #ddd8cf -outline "" -tags bulb$rk
        $c create text [expr {$x+20}] [expr {$y+100}] -anchor w -text $room -fill #222 -font {Helvetica 14 bold}
        $c create text [expr {$x+20}] [expr {$y+126}] -anchor w -text "Off" -fill #888 -font {Helvetica 12} -tags state$rk
        $c create rectangle [expr {$x+112}] [expr {$y+28}] [expr {$x+160}] [expr {$y+54}] -fill #ccc -outline "" -tags sw$rk
        $c create oval [expr {$x+114}] [expr {$y+30}] [expr {$x+136}] [expr {$y+52}] -fill white -outline "" -tags knob$rk
    }
    # The thermostat.
    $c create rectangle 650 122 1020 468 -fill white -outline "#e6e0d8"
    $c create text 670 146 -anchor w -text "Climate" -fill #222 -font {Helvetica 14 bold}
    $c create arc 715 180 955 420 -start -40 -extent 260 -style arc -outline #eee6dc -width 18
    $c create arc 715 180 955 420 -start 220 -extent 0 -style arc -outline #ff7a45 -width 18 -tags dial
    $c create text 835 290 -text "18.0°" -fill #222 -font {Helvetica 40 bold} -tags temp
    $c create text 835 340 -text "Heating to 21.5°" -fill #ff7a45 -font {Helvetica 12 bold}
    $c create text 670 445 -anchor w -text "CPU 41°C   Humidity 46%   Air good" -fill #777 -font {Helvetica 11} -tags stats
    set ::piRooms {"Living room" "Kitchen" "Bedroom" "Garden"}
    piAnim $c 0
}
proc piAnim {c n} {
    # The rooms light one by one, and each light is a GPIO pin.
    foreach room $::piRooms i {0 1 2 3} {
        set rk [string map {{ } _} $room]
        if {$n == 12 + $i * 14} {
            lassign [$c coords card$rk] x y
            $c itemconfigure bulb$rk -fill #ffcf4a
            $c itemconfigure card$rk -fill #fff8e6
            $c itemconfigure sw$rk -fill #34c759
            $c coords knob$rk [expr {$x+136}] [expr {$y+30}] [expr {$x+158}] [expr {$y+52}]
            $c itemconfigure state$rk -text [expr {$room eq "Garden" ? "Watering  12 min" : "On  80%"}] -fill #c51a4a
            $c itemconfigure pin[expr {11 + $i * 4}] -fill #ff3b30
            at [el] [tn sine 84 140 0.18]
        }
    }
    set glow [expr {0.75 + 0.25 * sin($n * 0.3)}]
    foreach room $::piRooms i {0 1 2 3} { set rk [string map {{ } _} $room]; if {$n > 12 + $i * 14} { $c itemconfigure bulb$rk -fill [hsv 0.12 0.75 $glow] } }
    set t [expr {min(1.0, $n / 90.0)}]
    $c itemconfigure dial -extent [expr {-260 * (0.2 + 0.6 * $t)}]
    $c itemconfigure temp -text [format "%.1f°" [expr {18.0 + 3.5 * $t}]]
    $c itemconfigure pwr -fill [expr {$n % 20 < 10 ? "#ff3b30" : "#5a1010"}]
    for {set p 0} {$p < 40} {incr p 7} { $c itemconfigure pin[expr {($p + $n) % 40}] -fill [expr {($n / 3 + $p) % 5 ? "#c9a227" : "#34c759"}] }
    later 33 [list piAnim $c [incr n]]
}
