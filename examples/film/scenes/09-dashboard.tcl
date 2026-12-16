# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 8. Know: a dashboard. A concept mock-up: it looks like an app and only
# plays a demo.

# Puts commas in a whole number.
proc dashFmt {v} { regsub -all {\d(?=(\d{3})+$)} [expr {int($v)}] {&,} }

# Small nav icons for the sidebar.
proc dashIcon {c kind x y col} {
    switch $kind {
        grid { foreach dx {-6 2} { foreach dy {-6 2} { $c create rectangle [expr {$x+$dx}] [expr {$y+$dy}] [expr {$x+$dx+5}] [expr {$y+$dy+5}] -fill $col -outline "" } } }
        chart { foreach dx {-6 -1 4} h {5 9 12} { $c create rectangle [expr {$x+$dx}] [expr {$y+6-$h}] [expr {$x+$dx+3}] [expr {$y+6}] -fill $col -outline "" } }
        users { $c create oval [expr {$x-3}] [expr {$y-7}] [expr {$x+3}] [expr {$y-1}] -fill $col -outline ""; $c create arc [expr {$x-7}] [expr {$y+1}] [expr {$x+7}] [expr {$y+13}] -start 0 -extent 180 -fill $col -outline "" }
        box { $c create rectangle [expr {$x-6}] [expr {$y-5}] [expr {$x+6}] [expr {$y+6}] -outline $col -width 2; $c create line [expr {$x-6}] [expr {$y-1}] [expr {$x+6}] [expr {$y-1}] -fill $col -width 2 }
        tag { $c create polygon [expr {$x-6}] [expr {$y-6}] [expr {$x+1}] [expr {$y-6}] [expr {$x+7}] $y [expr {$x}] [expr {$y+7}] [expr {$x-6}] [expr {$y+1}] -fill "" -outline $col -width 2 }
        gear { $c create oval [expr {$x-6}] [expr {$y-6}] [expr {$x+6}] [expr {$y+6}] -outline $col -width 3 -dash {3 2}; $c create oval [expr {$x-2}] [expr {$y-2}] [expr {$x+2}] [expr {$y+2}] -fill $col -outline "" }
        bell { $c create arc [expr {$x-6}] [expr {$y-7}] [expr {$x+6}] [expr {$y+7}] -start 0 -extent 180 -fill $col -outline ""; $c create rectangle [expr {$x-6}] $y [expr {$x+6}] [expr {$y+4}] -fill $col -outline ""; $c create oval [expr {$x-2}] [expr {$y+5}] [expr {$x+2}] [expr {$y+9}] -fill $col -outline "" }
        cal { $c create rectangle [expr {$x-6}] [expr {$y-5}] [expr {$x+6}] [expr {$y+6}] -outline $col -width 1.5; $c create line [expr {$x-6}] [expr {$y-1}] [expr {$x+6}] [expr {$y-1}] -fill $col; foreach dx {-3 3} { $c create line [expr {$x+$dx}] [expr {$y-8}] [expr {$x+$dx}] [expr {$y-3}] -fill $col -width 1.5 } }
    }
}
# A white card with a soft shadow and a title.
proc dashCard {c x0 y0 x1 y1 title {sub ""}} {
    shadow $c $x0 $y0 $x1 $y1 12 #f4f6fb 6 #334155
    rrect $c $x0 $y0 $x1 $y1 12 -fill #ffffff -outline #e6e9f0
    if {$title ne ""} {
        $c create text [expr {$x0+18}] [expr {$y0+22}] -anchor w -text $title -fill #0f172a -font {Helvetica 12 bold}
        icon $c dots [expr {$x1-22}] [expr {$y0+22}] #94a3b8 0.8
    }
    if {$sub ne ""} { $c create text [expr {$x0+18}] [expr {$y0+40}] -anchor w -text $sub -fill #94a3b8 -font {Helvetica 9} }
}
proc sceneDash {} {
    set c [stage #f4f6fb]
    # The sidebar.
    $c create rectangle 0 0 220 720 -fill #0f172a -outline ""
    rrect $c 20 20 50 50 9 -fill #6366f1 -outline ""
    $c create polygon 28 42 35 28 39 36 42 31 44 42 -fill white -outline ""
    $c create text 62 35 -anchor w -text "Lumenly" -fill white -font {Helvetica 16 bold}
    $c create text 20 82 -anchor w -text "MAIN" -fill #64748b -font {Helvetica 8 bold}
    set y 110
    foreach {lbl ic badge} {Overview grid "" Reports chart "" Customers users "" Orders box 12 Products tag "" Settings gear ""} {
        if {$lbl eq "Overview"} {
            rrect $c 12 [expr {$y-17}] 208 [expr {$y+17}] 8 -fill #1e293b -outline ""
            $c create rectangle 12 [expr {$y-10}] 15 [expr {$y+10}] -fill #818cf8 -outline ""
        }
        set col [expr {$lbl eq "Overview" ? "#ffffff" : "#94a3b8"}]
        dashIcon $c $ic 36 $y $col
        $c create text 56 $y -anchor w -text $lbl -fill $col -font {Helvetica 11 bold}
        if {$badge ne ""} {
            rrect $c 172 [expr {$y-9}] 198 [expr {$y+9}] 9 -fill #6366f1 -outline ""
            $c create text 185 $y -text $badge -fill white -font {Helvetica 8 bold}
        }
        incr y 42
        if {$lbl eq "Products"} { $c create text 20 [expr {$y-8}] -anchor w -text "WORKSPACE" -fill #64748b -font {Helvetica 8 bold}; incr y 18 }
    }
    rrect $c 16 560 204 700 12 -fill #1e1b4b -outline ""
    $c create oval 150 568 230 648 -fill #312e81 -outline ""
    $c create text 32 588 -anchor w -text "Upgrade to Pro" -fill white -font {Helvetica 11 bold}
    $c create text 32 618 -anchor nw -width 150 -text "Forecasts, cohorts and\nunlimited seats." -fill #a5b4fc -font {Helvetica 9}
    rrect $c 32 658 142 686 8 -fill #6366f1 -outline ""
    $c create text 87 672 -text "See plans" -fill white -font {Helvetica 9 bold}
    # The header.
    $c create rectangle 220 0 1280 64 -fill #ffffff -outline ""
    $c create line 220 64 1280 64 -fill #e6e9f0
    $c create text 244 24 -anchor w -text "Overview" -fill #0f172a -font {Helvetica 17 bold}
    $c create text 244 46 -anchor w -text "Welcome back, Priya. Here is how the store is doing." -fill #64748b -font {Helvetica 9}
    rrect $c 640 16 860 48 16 -fill #f1f5f9 -outline ""
    icon $c search 660 32 #94a3b8 0.8
    $c create text 676 32 -anchor w -text "Search orders, people..." -fill #94a3b8 -font {Helvetica 10}
    rrect $c 872 16 1112 48 8 -fill #ffffff -outline #dbe1ea -tags datepill
    dashIcon $c cal 892 32 #475569
    $c create text 908 32 -anchor w -text "Nov 16 - Dec 15, 2026" -fill #0f172a -font {Helvetica 10 bold}
    $c create polygon 1092 29 1100 29 1096 35 -fill #64748b -outline ""
    dashIcon $c bell 1146 30 #64748b
    $c create oval 1150 20 1158 28 -fill #ef4444 -outline white -width 2
    $c create oval 1180 16 1212 48 -fill #f59e0b -outline ""
    $c create oval 1184 20 1208 44 -fill #fbbf24 -outline ""
    $c create text 1196 32 -text PR -fill #78350f -font {Helvetica 9 bold}
    $c create oval 1204 40 1214 50 -fill #22c55e -outline white -width 2
    $c create text 1222 32 -anchor w -text "Priya" -fill #0f172a -font {Helvetica 10 bold}
    # The KPI cards, each with a sparkline and a change badge.
    set ::dashKpi {}
    foreach i {0 1 2 3} lbl {"Total revenue" "Active users" "Orders" "Conversion"} goal {284390 18432 3921 3.84} kind {money int int pct} d {"+12.4%" "+8.1%" "-2.3%" "+0.6%"} col {#6366f1 #0ea5e9 #f97316 #10b981} {
        set x0 [expr {240 + $i*258}]; set x1 [expr {$x0 + 246}]
        dashCard $c $x0 80 $x1 192 ""
        rrect $c [expr {$x0+16}] 94 [expr {$x0+40}] 118 7 -fill [mix #ffffff $col 0.15] -outline ""
        $c create oval [expr {$x0+24}] 102 [expr {$x0+32}] 110 -fill $col -outline ""
        $c create text [expr {$x0+50}] 106 -anchor w -text $lbl -fill #64748b -font {Helvetica 10 bold}
        set up [expr {[string index $d 0] eq "+"}]
        set w [expr {[font measure {Helvetica 9 bold} $d] + 22}]
        rrect $c [expr {$x1-16-$w}] 96 [expr {$x1-16}] 116 10 -fill [expr {$up ? "#dcfce7" : "#fee2e2"}] -outline ""
        $c create text [expr {$x1-16-$w/2+4}] 106 -text $d -fill [expr {$up ? "#15803d" : "#b91c1c"}] -font {Helvetica 9 bold}
        $c create text [expr {$x1-12-$w}] 106 -text [expr {$up ? "▲" : "▼"}] -fill [expr {$up ? "#15803d" : "#b91c1c"}] -font {Helvetica 6} -anchor w
        $c create text [expr {$x0+18}] 146 -anchor w -text 0 -fill #0f172a -font {Helvetica 22 bold} -tags dkpi$i
        $c create text [expr {$x0+18}] 174 -anchor w -text "vs. previous 30 days" -fill #94a3b8 -font {Helvetica 8}
        set pts {}
        for {set k 0} {$k < 16} {incr k} {
            set v [expr {0.5 + 0.28*sin($k*0.9 + $i) + ($up ? 1 : -1) * 0.025*$k + 0.1*sin($k*2.3)}]
            lappend pts [expr {$x0 + 140 + $k*6.4}] [expr {176 - 34*$v}]
        }
        $c create line $x0 0 $x0 0 -fill $col -width 2 -smooth 1 -capstyle round -tags dspark$i
        lappend ::dashKpi $goal $kind $pts
    }
    # The revenue chart: gridlines, axis labels, last period dashed.
    dashCard $c 240 206 860 474 "Revenue over time" "Gross sales per day, all channels"
    foreach {lbl col dash} {"This period" #6366f1 "" "Last period" #cbd5e1 {4 3}} x {600 712} {
        $c create line $x 228 [expr {$x+16}] 228 -fill $col -width 3 -dash $dash
        $c create text [expr {$x+22}] 228 -anchor w -text $lbl -fill #64748b -font {Helvetica 9}
    }
    set ::dashBase 444; set ::dashTop 266
    foreach g {0 1 2 3 4} lbl {0 3k 6k 9k 12k} {
        set gy [expr {444 - $g*44.5}]
        $c create line 296 $gy 840 $gy -fill [expr {$g ? "#eef1f6" : "#dbe1ea"}] -dash [expr {$g ? {2 3} : ""}]
        $c create text 286 $gy -anchor e -text $lbl -fill #94a3b8 -font {Helvetica 8}
    }
    foreach k {0 6 12 18 24 29} lbl {"Nov 16" "Nov 22" "Nov 28" "Dec 4" "Dec 10" "Dec 15"} {
        $c create text [expr {300 + $k*18.6}] 460 -text $lbl -fill #94a3b8 -font {Helvetica 8}
    }
    set ::dashPts {}; set prev {}
    for {set k 0} {$k < 30} {incr k} {
        set x [expr {300 + $k*18.6}]
        set v [expr {5.2 + 0.12*$k + 1.3*sin($k*0.42) + 0.7*sin($k*1.37 + 1) + ($k > 22 ? 0.25*($k-22) : 0)}]
        lappend ::dashPts $x [expr {444 - $v*14.83}]
        lappend prev $x [expr {444 - (4.6 + 0.06*$k + 1.1*sin($k*0.38 + 2) + 0.5*sin($k*1.1))*14.83}]
    }
    $c create line $prev -fill #cbd5e1 -width 2 -dash {4 3} -smooth 1
    for {set b 0} {$b < 7} {incr b} {
        $c create polygon 0 0 0 0 0 0 -fill [mix #c7d2fe #ffffff [expr {0.15 + $b*0.13}]] -outline "" -tags darea$b
    }
    $c create line 0 0 0 0 -fill #6366f1 -width 3 -smooth 1 -capstyle round -tags dline
    $c create oval 0 0 0 0 -fill #6366f1 -outline white -width 2 -tags dhead
    # The hover tooltip.
    $c create line 0 0 0 0 -fill #a5b4fc -dash {3 3} -tags {dtip dtipl} -state hidden
    $c create oval 0 0 0 0 -fill white -outline #6366f1 -width 3 -tags {dtip dtipd} -state hidden
    $c create polygon 0 0 0 0 0 0 -smooth 1 -splinesteps 6 -fill #0f172a -outline "" -tags {dtip dtipb} -state hidden
    $c create text 0 0 -anchor w -fill #94a3b8 -font {Helvetica 8} -tags {dtip dtipt1} -state hidden
    $c create text 0 0 -anchor w -fill white -font {Helvetica 11 bold} -tags {dtip dtipt2} -state hidden
    $c create text 0 0 -anchor w -fill #4ade80 -font {Helvetica 8 bold} -tags {dtip dtipt3} -state hidden
    # The donut of sales by channel.
    dashCard $c 872 206 1260 474 "Sales by channel" "Share of revenue"
    set ::dashDonut {0.42 #6366f1 0.27 #0ea5e9 0.19 #f97316 0.12 #e2e8f0}
    $c create oval 912 274 1072 434 -outline #f1f5f9 -width 24
    for {set k 0} {$k < 4} {incr k} { $c create arc 912 274 1072 434 -style arc -start 90 -extent 0 -outline [lindex $::dashDonut [expr {$k*2+1}]] -width 24 -tags darc$k }
    $c create text 992 344 -text "\$0" -fill #0f172a -font {Helvetica 16 bold} -tags ddonut
    $c create text 992 366 -text "total sales" -fill #94a3b8 -font {Helvetica 8}
    foreach k {0 1 2 3} lbl {Online Retail Wholesale Other} {
        set ly [expr {296 + $k*36}]
        rrect $c 1098 [expr {$ly-5}] 1108 [expr {$ly+5}] 3 -fill [lindex $::dashDonut [expr {$k*2+1}]] -outline ""
        $c create text 1116 $ly -anchor w -text $lbl -fill #475569 -font {Helvetica 10}
        $c create text 1240 $ly -anchor e -text "[expr {int([lindex $::dashDonut [expr {$k*2}]]*100)}]%" -fill #0f172a -font {Helvetica 10 bold}
    }
    # Weekly sessions as bars.
    dashCard $c 240 488 500 706 "Sessions" "This week"
    foreach k {0 1 2 3 4 5 6} d {M T W T F S S} {
        $c create text [expr {274 + $k*33}] 690 -text $d -fill #94a3b8 -font {Helvetica 8}
        rrect $c [expr {264 + $k*33}] 548 [expr {284 + $k*33}] 678 6 -fill #f1f5f9 -outline ""
        $c create rectangle [expr {264 + $k*33}] 678 [expr {284 + $k*33}] 678 -fill [expr {$k == 4 ? "#6366f1" : "#c7d2fe"}] -outline "" -tags dbar$k
    }
    # Recent orders, with status pills.
    dashCard $c 512 488 960 706 "Recent orders"
    $c create text 880 510 -anchor e -text "View all" -fill #6366f1 -font {Helvetica 9 bold}
    foreach x {530 610 760 860} h {ORDER CUSTOMER AMOUNT STATUS} { $c create text $x 538 -anchor w -text $h -fill #94a3b8 -font {Helvetica 8 bold} }
    $c create line 528 550 944 550 -fill #eef1f6
    set y 568
    foreach {id who amt st} {#4821 "Elena Ruiz" 248.00 Paid #4820 "Tomas Berg" 1,120.50 Shipped #4819 "Amara Osei" 89.90 Pending #4818 "Kenji Mori" 412.00 Paid #4817 "Lea Fischer" 56.40 Refunded} {
        rrect $c 524 [expr {$y-13}] 948 [expr {$y+13}] 6 -fill #ffffff -outline "" -tags drow[expr {($y-568)/27}]
        $c create text 530 $y -anchor w -text $id -fill #475569 -font {Helvetica 9 bold}
        set hue [expr {[string length $who] * 0.07}]
        $c create oval 610 [expr {$y-9}] 628 [expr {$y+9}] -fill [hsv $hue 0.45 0.9] -outline ""
        $c create text 619 $y -text [string index $who 0] -fill white -font {Helvetica 8 bold}
        $c create text 636 $y -anchor w -text $who -fill #0f172a -font {Helvetica 9}
        $c create text 760 $y -anchor w -text "\$$amt" -fill #0f172a -font {Helvetica 9 bold}
        lassign [dict get {Paid {#dcfce7 #15803d} Shipped {#dbeafe #1d4ed8} Pending {#fef3c7 #b45309} Refunded {#fee2e2 #b91c1c}} $st] bg fg
        set w [expr {[font measure {Helvetica 8 bold} $st] + 22}]
        rrect $c 860 [expr {$y-9}] [expr {860+$w}] [expr {$y+9}] 9 -fill $bg -outline ""
        $c create oval 866 [expr {$y-2}] 870 [expr {$y+2}] -fill $fg -outline ""
        $c create text [expr {874}] $y -anchor w -text $st -fill $fg -font {Helvetica 8 bold}
        incr y 27
    }
    $c raise all
    # Top regions with progress bars.
    dashCard $c 972 488 1260 706 "Top regions"
    set ::dashReg {0.38 0.24 0.17 0.12 0.09}
    foreach k {0 1 2 3 4} r {"North Coast" "Eastern Plains" "Lakeshore" "Highlands" "Southern Isles"} {
        set ry [expr {534 + $k*34}]
        $c create oval 990 [expr {$ry-6}] 1004 [expr {$ry+8}] -fill [hsv [expr {0.55 + $k*0.08}] 0.35 0.95] -outline ""
        $c create text 1012 $ry -anchor w -text $r -fill #0f172a -font {Helvetica 9}
        $c create text 1242 $ry -anchor e -text "0%" -fill #475569 -font {Helvetica 9 bold} -tags dregt$k
        $c create line 990 [expr {$ry+15}] 1242 [expr {$ry+15}] -fill #eef1f6 -width 5 -capstyle round
        $c create line 990 [expr {$ry+15}] 991 [expr {$ry+15}] -fill [hsv [expr {0.66 - $k*0.04}] 0.6 0.9] -width 5 -capstyle round -tags dreg$k
    }
    set ::dashTip -1
    dashAnim $c [clock milliseconds]
}
# Points of the revenue curve up to fraction F, the last one cut between two.
proc dashCurve {f} {
    set n [expr {[llength $::dashPts] / 2}]
    set p [expr {$f * ($n - 1)}]
    set k [expr {int($p)}]
    set out [lrange $::dashPts 0 [expr {$k*2+1}]]
    if {$k < $n - 1} {
        set g [expr {$p - $k}]
        lassign [lrange $::dashPts [expr {$k*2}] [expr {$k*2+3}]] ax ay bx by
        lappend out [expr {$ax + ($bx-$ax)*$g}] [expr {$ay + ($by-$ay)*$g}]
    }
    return $out
}
proc dashAnim {c t0} {
    set t [expr {[clock milliseconds] - $t0}]
    # The KPI numbers count up and their sparklines draw in.
    set e [ease [seg $t 0 1200]]
    foreach i {0 1 2 3} {goal kind pts} $::dashKpi {
        set v [expr {$goal * (1 - pow(1 - [seg $t 0 1200], 3))}]
        switch $kind {
            money { set s "\$[dashFmt $v]" }
            int { set s [dashFmt $v] }
            pct { set s [format %.2f%% $v] }
        }
        $c itemconfigure dkpi$i -text $s
        set m [expr {max(2, int(16 * [seg $t [expr {100 + $i*80}] [expr {900 + $i*80}]]))}]
        $c coords dspark$i [lrange $pts 0 [expr {$m*2-1}]]
    }
    # The date picker is pressed at the click.
    $c itemconfigure datepill -fill [expr {$t > 200 && $t < 340 ? "#eef2ff" : "#ffffff"}] -outline [expr {$t > 200 && $t < 340 ? "#818cf8" : "#dbe1ea"}]
    # The area chart draws in left to right; gradient bands fill under it.
    set f [ease [seg $t 250 1300]]
    if {$f > 0.02 && $f <= 1.0 && ($t < 1400)} {
        set top [dashCurve $f]
        $c coords dline $top
        lassign [lrange $top end-1 end] hx hy
        $c coords dhead [expr {$hx-5}] [expr {$hy-5}] [expr {$hx+5}] [expr {$hy+5}]
        set x0 [lindex $top 0]
        for {set b 0} {$b < 7} {incr b} {
            set a {}; set z {}
            foreach {x y} $top {
                lappend a $x [expr {$y + ($::dashBase-$y)*$b/7.0}]
                set z [linsert $z 0 $x [expr {$y + ($::dashBase-$y)*($b+1)/7.0 + 1}]]
            }
            $c coords darea$b [concat $a $z]
        }
        $c raise dline; $c raise dhead
    }
    if {$t >= 1400} { $c itemconfigure dhead -state hidden }
    # The tooltip pops at the ding and hops at each tick.
    set idx [expr {$t < 2200 ? 22 : ($t < 2500 ? 25 : 28)}]
    if {$t >= 1300} {
        set tx [lindex $::dashPts [expr {$idx*2}]]
        if {$::dashTip < 0} { set ::dashTip $tx; $c itemconfigure dtip -state normal }
        set ::dashTip [expr {$::dashTip + ($tx - $::dashTip) * 0.25}]
        set x $::dashTip
        set k [expr {min(28, int(($x - 300) / 18.6))}]
        set g [expr {($x - 300) / 18.6 - $k}]
        set y [expr {[lindex $::dashPts [expr {$k*2+1}]] * (1-$g) + [lindex $::dashPts [expr {$k*2+3}]] * $g}]
        set pop [ease [seg $t 1300 1450]]
        $c coords dtipl $x 252 $x $::dashBase
        set r [expr {6 * $pop}]
        $c coords dtipd [expr {$x-$r}] [expr {$y-$r}] [expr {$x+$r}] [expr {$y+$r}]
        set bx [expr {$x - 150}]; set by [expr {$y - 70}]
        set bw [expr {130 * (0.6 + 0.4*$pop)}]
        set bx1 [expr {$bx + $bw}]; set by1 [expr {$by + 54}]
        $c coords dtipb [expr {$bx+8}] $by [expr {$bx1-8}] $by $bx1 $by $bx1 [expr {$by+8}] $bx1 [expr {$by1-8}] $bx1 $by1 [expr {$bx1-8}] $by1 [expr {$bx+8}] $by1 $bx $by1 $bx [expr {$by1-8}] $bx [expr {$by+8}] $bx $by
        set day [expr {round(($x - 300) / 18.6)}]
        set val [expr {(444 - $y) / 14.83 * 1000}]
        $c coords dtipt1 [expr {$bx+12}] [expr {$by+13}]
        $c coords dtipt2 [expr {$bx+12}] [expr {$by+30}]
        $c coords dtipt3 [expr {$bx+12}] [expr {$by+45}]
        set dd [expr {16 + $day}]
        $c itemconfigure dtipt1 -text [expr {$dd > 30 ? "Dec [expr {$dd-30}], 2026" : "Nov $dd, 2026"}]
        $c itemconfigure dtipt2 -text "\$[dashFmt $val]"
        $c itemconfigure dtipt3 -text "▲ [format %.1f [expr {6 + $day*0.3}]]% vs last"
        $c raise dtip
    }
    # The donut sweeps round; its total counts up.
    set d [ease [seg $t 300 1500]]
    set start 90.0
    for {set k 0} {$k < 4} {incr k} {
        set ext [expr {-359.9 * [lindex $::dashDonut [expr {$k*2}]] * $d}]
        $c itemconfigure darc$k -start $start -extent $ext
        set start [expr {$start + $ext}]
    }
    $c itemconfigure ddonut -text "\$[format %.1f [expr {284.4 * $d}]]k"
    # Bars rise one after another; region bars fill.
    foreach k {0 1 2 3 4 5 6} h {62 78 70 96 118 84 74} {
        set g [ease [seg $t [expr {500 + $k*70}] [expr {1100 + $k*70}]]]
        $c coords dbar$k [expr {264 + $k*33}] [expr {678 - $h*$g}] [expr {284 + $k*33}] 678
    }
    foreach k {0 1 2 3 4} p $::dashReg {
        set g [ease [seg $t [expr {700 + $k*90}] [expr {1500 + $k*90}]]]
        set ry [expr {534 + $k*34 + 15}]
        $c coords dreg$k 990 $ry [expr {990 + 252 * $p / 0.38 * $g}] $ry
        $c itemconfigure dregt$k -text "[expr {int(100 * $p * $g)}]%"
    }
    # A row of the table lights up at each tick.
    set hl [expr {$t >= 2500 ? 2 : ($t >= 2200 ? 1 : -1)}]
    for {set k 0} {$k < 5} {incr k} { $c itemconfigure drow$k -fill [expr {$k == $hl ? "#f5f7ff" : "#ffffff"}] }
    later 16 [list dashAnim $c $t0]
}
