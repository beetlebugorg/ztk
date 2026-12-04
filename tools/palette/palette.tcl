# palette.tcl --
#
# The palette of the modern theme: neutral hue 85, accent hue 222, in
# OKLCH.  See palette.md.  A color with alpha in ztk is here as the color
# over the background.  The theme reads [dict get $palette $scheme key].
#
# accentPalette makes the accent colors from a system accent color.  It
# keeps the hue and chroma of the color and moves only the lightness,
# until each contrast rule passes.

namespace eval ::ttk::theme::modern {
    variable palette {
	light {
	    bg             #f4f2ef
	    surface        #fdfcf8
	    field          #fdfcf8
	    raised         #fffefb
	    chrome         #eae8e4
	    hover          #eae8e4
	    pressed        #e1dfdb
	    track          #edebe7
	    fg             #201e1a
	    muted          #6b6862
	    border         #c9c7c2
	    borderstrong   #88857f
	    accent         #397b91
	    accenthover    #2e7187
	    accentpressed  #22677c
	    accentfg       #fffdfa
	    accentsoft     #d2ddde
	    ring           #5394ab
	    selectbg       #b4e0f0
	    selectfg       #201e1a
	    disabledfg     #95928c
	    disabledbg     #eeede9
	    menubg         #fffefb
	    menuhover      #eae8e4
	    tipbg          #302e29
	    tipfg          #f8f7f3
	    thumb          #8a8781
	    thumbhover     #6d6a64
	    knob           #fffefc
	    success        #428252
	    successfg      #fffdfa
	    warning        #9c6b2c
	    warningfg      #fffdfa
	    danger         #ac6058
	    dangerfg       #fffdfa
	    white          #fffdfa
	    ink            #13110e
	    ringwidth      2
	    ringoffset     2
	}
	dark {
	    bg             #1a1814
	    surface        #211f1b
	    field          #211f1b
	    raised         #272521
	    chrome         #14120f
	    hover          #302e29
	    pressed        #373530
	    track          #25231e
	    fg             #edebe7
	    muted          #bebbb6
	    border         #43413c
	    borderstrong   #7a7771
	    accent         #2f7287
	    accenthover    #35788d
	    accentpressed  #3c7d94
	    accentfg       #fffdfa
	    accentsoft     #203134
	    ring           #90d3eb
	    selectbg       #153e4b
	    selectfg       #edebe7
	    disabledfg     #5d5a55
	    disabledbg     #23211d
	    menubg         #272521
	    menuhover      #35332e
	    tipbg          #e0ded9
	    tipfg          #201e1a
	    thumb          #706d67
	    thumbhover     #8d8a84
	    knob           #f0eeea
	    success        #7cbe8a
	    successfg      #13110e
	    warning        #daa668
	    warningfg      #13110e
	    danger         #ec9a90
	    dangerfg       #13110e
	    white          #fffdfa
	    ink            #13110e
	    ringwidth      2
	    ringoffset     0
	}
	hc-light {
	    bg             #fdfcf8
	    surface        #fffefd
	    field          #fffefd
	    raised         #fffefd
	    chrome         #fdfcf8
	    hover          #f0eeea
	    pressed        #eae8e4
	    track          #fdfcf8
	    fg             #080705
	    muted          #524f4a
	    border         #77746e
	    borderstrong   #6f6c66
	    accent         #185f74
	    accenthover    #07556a
	    accentpressed  #004b5e
	    accentfg       #fffdfa
	    accentsoft     #d4e0e0
	    ring           #004355
	    selectbg       #185f74
	    selectfg       #fffdfa
	    disabledfg     #6f6c66
	    disabledbg     #fdfcf8
	    menubg         #fffefd
	    menuhover      #f0eeea
	    tipbg          #080705
	    tipfg          #fdfcf8
	    thumb          #77746e
	    thumbhover     #5a5852
	    knob           #fffefc
	    success        #236436
	    successfg      #fffdfa
	    warning        #7c4e02
	    warningfg      #fffdfa
	    danger         #8a423b
	    dangerfg       #fffdfa
	    white          #fffdfa
	    ink            #13110e
	    ringwidth      3
	    ringoffset     2
	}
	hc-dark {
	    bg             #0a0906
	    surface        #0c0b08
	    field          #0c0b08
	    raised         #0f0d0a
	    chrome         #0a0906
	    hover          #262420
	    pressed        #302e29
	    track          #0a0906
	    fg             #fcfaf6
	    muted          #d2d0cb
	    border         #7d7a74
	    borderstrong   #98958f
	    accent         #76b8d0
	    accenthover    #6dafc6
	    accentpressed  #65a7be
	    accentfg       #13110e
	    accentsoft     #283a3f
	    ring           #9cdff7
	    selectbg       #76b8d0
	    selectfg       #13110e
	    disabledfg     #8d8a84
	    disabledbg     #0a0906
	    menubg         #0f0d0a
	    menuhover      #262420
	    tipbg          #fcfaf6
	    tipfg          #080705
	    thumb          #98958f
	    thumbhover     #b6b4af
	    knob           #080705
	    success        #98daa5
	    successfg      #13110e
	    warning        #f6c183
	    warningfg      #13110e
	    danger         #ffbab1
	    dangerfg       #13110e
	    white          #fffdfa
	    ink            #13110e
	    ringwidth      3
	    ringoffset     2
	}
    }
}

namespace eval ::ttk::theme::modern::okl {
    variable pi [expr {acos(-1.0)}]

    proc lin2s {x} {
        expr {$x <= 0.0031308 ? 12.92 * $x : 1.055 * pow($x, 1 / 2.4) - 0.055}
    }
    proc s2lin {x} {
        expr {$x <= 0.04045 ? $x / 12.92 : pow(($x + 0.055) / 1.055, 2.4)}
    }
    # OKLab to linear sRGB.
    proc lab2lin {L a b} {
        set l_ [expr {$L + 0.3963377774 * $a + 0.2158037573 * $b}]
        set m_ [expr {$L - 0.1055613458 * $a - 0.0638541728 * $b}]
        set s_ [expr {$L - 0.0894841775 * $a - 1.2914855480 * $b}]
        set l [expr {$l_ * $l_ * $l_}]
        set m [expr {$m_ * $m_ * $m_}]
        set s [expr {$s_ * $s_ * $s_}]
        list [expr {4.0767416621 * $l - 3.3077115913 * $m + 0.2309699292 * $s}] \
             [expr {-1.2684380046 * $l + 2.6097574011 * $m - 0.3413193965 * $s}] \
             [expr {-0.0041960863 * $l - 0.7034186147 * $m + 1.7076147010 * $s}]
    }
    proc cbrt {v} {
        expr {$v < 0 ? -pow(-$v, 1.0 / 3) : pow($v, 1.0 / 3)}
    }
    # Hex to OKLCH: a list of L, C, and hue in degrees.
    proc hex2lch {x} {
        variable pi
        scan $x "#%2x%2x%2x" r g b
        set r [s2lin [expr {$r / 255.0}]]
        set g [s2lin [expr {$g / 255.0}]]
        set b [s2lin [expr {$b / 255.0}]]
        set l [cbrt [expr {0.4122214708 * $r + 0.5363325363 * $g + 0.0514459929 * $b}]]
        set m [cbrt [expr {0.2119034982 * $r + 0.6806995451 * $g + 0.1073969566 * $b}]]
        set s [cbrt [expr {0.0883024619 * $r + 0.2817188376 * $g + 0.6299787005 * $b}]]
        set L [expr {0.2104542553 * $l + 0.7936177850 * $m - 0.0040720468 * $s}]
        set A [expr {1.9779984951 * $l - 2.4285922050 * $m + 0.4505937099 * $s}]
        set B [expr {0.0259040371 * $l + 0.7827717662 * $m - 0.8086757660 * $s}]
        set h [expr {fmod(atan2($B, $A) * (180.0 / $pi), 360.0)}]
        if {$h < 0} { set h [expr {$h + 360.0}] }
        list $L [expr {hypot($A, $B)}] $h
    }
    proc lch2lin {L C h} {
        variable pi
        set hr [expr {$h * ($pi / 180.0)}]
        lab2lin $L [expr {$C * cos($hr)}] [expr {$C * sin($hr)}]
    }
    proc ingamut {rgb} {
        foreach v $rgb {
            if {$v < -1e-6 || $v > 1 + 1e-6} { return 0 }
        }
        return 1
    }
    # OKLCH to hex.  Out of gamut: keep L and hue, cut the chroma.
    proc oklch {L C h} {
        set rgb [lch2lin $L $C $h]
        if {![ingamut $rgb]} {
            set lo 0.0
            set hi $C
            for {set i 0} {$i < 24} {incr i} {
                set mid [expr {($lo + $hi) / 2}]
                if {[ingamut [lch2lin $L $mid $h]]} { set lo $mid } else { set hi $mid }
            }
            set rgb [lch2lin $L $lo $h]
        }
        set out #
        foreach v $rgb {
            set v [lin2s [expr {min(1.0, max(0.0, $v))}]]
            append out [format %02x [expr {int(min(1.0, max(0.0, $v)) * 255 + 0.5)}]]
        }
        return $out
    }
    # WCAG 2.x relative luminance and contrast ratio.
    proc lum {x} {
        scan $x "#%2x%2x%2x" r g b
        expr {0.2126 * [s2lin [expr {$r / 255.0}]] + 0.7152 * [s2lin [expr {$g / 255.0}]]
              + 0.0722 * [s2lin [expr {$b / 255.0}]]}
    }
    proc cr {a b} {
        set la [lum $a]
        set lb [lum $b]
        if {$la < $lb} { lassign [list $lb $la] la lb }
        expr {($la + 0.05) / ($lb + 0.05)}
    }
    proc step {L d} {
        expr {round(($L + $d) * 10000) / 10000.0}
    }
}

# accentPalette --
#
#	Makes the accent colors of one scheme from a system accent color.
#	rgb: "#rrggbb".  scheme: light, dark, hc-light, or hc-dark.
#	Returns a dict: accent accenthover accentpressed accentfg ring
#	selectbg selectfg.  Gives an error if no lightness passes.

proc ::ttk::theme::modern::accentPalette {rgb {scheme light}} {
    variable palette
    set base [dict get $palette $scheme]
    foreach k {bg surface raised white ink} { set $k [dict get $base $k] }
    set basefg [dict get $base fg]
    set hc [string match hc-* $scheme]
    set dark [string match *dark $scheme]
    lassign [okl::hex2lch $rgb] Lu Cu h
    # Hover and pressed: darker in light and in HC, lighter in dark.
    lassign [dict get {light {-0.035 -0.07} dark {0.02 0.04}
        hc-light {-0.035 -0.07} hc-dark {-0.03 -0.055}} $scheme] dH dP
    # A 2 px gap of bg between ring and control: light and HC.
    set gap [expr {$scheme ne "dark"}]
    set fgmin [expr {$hc ? 7.0 : 4.5}]
    set grid {}
    for {set i 0} {$i < 313} {incr i} {
        lappend grid [expr {round((0.20 + $i * 0.0025) * 10000) / 10000.0}]
    }
    set n [llength $grid]
    set i0 0
    set best Inf
    for {set i 0} {$i < $n} {incr i} {
        set d [expr {abs([lindex $grid $i] - $Lu)}]
        if {$d < $best} { set best $d; set i0 $i }
    }
    set order [list $i0]
    for {set d 1} {$d < $n} {incr d} {
        if {$i0 - $d >= 0} { lappend order [expr {$i0 - $d}] }
        if {$i0 + $d < $n} { lappend order [expr {$i0 + $d}] }
    }
    foreach i $order {
        set L [lindex $grid $i]
        set a [okl::oklch $L $Cu $h]
        set ah [okl::oklch [expr {$L + $dH}] $Cu $h]
        set ap [okl::oklch [expr {$L + $dP}] $Cu $h]
        if {[okl::cr $a $bg] < 3 || [okl::cr $a $surface] < 3
                || [okl::cr $ah $bg] < 3 || [okl::cr $ap $bg] < 3} {
            continue
        }
        foreach fg [list $white $ink] {
            if {[okl::cr $fg $a] < $fgmin || [okl::cr $fg $ah] < $fgmin
                    || [okl::cr $fg $ap] < $fgmin} {
                continue
            }
            # The ring.  With a gap and no HC: the lightest that passes.
            # Else from L outward: darker first in light, lighter first
            # in dark.
            set vs [list $bg $surface $raised]
            if {!$gap} { lappend vs $a $ah }
            set rmin [expr {$hc ? 7.0 : 3.0}]
            set ring {}
            for {set d 1} {$d < $n && $ring eq {}} {incr d} {
                if {$gap && !$hc} {
                    set js {}
                    for {set j [expr {$n - 1}]} {$j >= 0} {incr j -1} { lappend js $j }
                    set d $n
                } else {
                    set js [expr {$dark ? [list [expr {$i + $d}] [expr {$i - $d}]]
                                        : [list [expr {$i - $d}] [expr {$i + $d}]]}]
                }
                foreach j $js {
                    if {$j < 0 || $j >= $n} { continue }
                    set r [okl::oklch [lindex $grid $j] $Cu $h]
                    set ok 1
                    foreach v $vs {
                        if {[okl::cr $r $v] < $rmin} { set ok 0; break }
                    }
                    if {$ok && $hc && [okl::cr $r $a] < 1.5} { set ok 0 }
                    if {$ok} { set ring $r; break }
                }
            }
            if {$ring eq {}} { continue }
            if {$hc} {
                set sel $a
                set sfg $fg
            } else {
                set Cs [expr {min($Cu, 0.05)}]
                set Ls [expr {$dark ? 0.34 : 0.88}]
                set sel {}
                while {$Ls > 0.05 && $Ls < 0.99} {
                    set s [okl::oklch $Ls $Cs $h]
                    if {[okl::cr $basefg $s] >= 7} { set sel $s; break }
                    set Ls [okl::step $Ls [expr {$dark ? 0.0025 : -0.0025}]]
                }
                set sfg $basefg
            }
            return [dict create accent $a accenthover $ah accentpressed $ap \
                    accentfg $fg ring $ring selectbg $sel selectfg $sfg]
        }
    }
    return -code error "no lightness of $rgb passes the rules of $scheme"
}
