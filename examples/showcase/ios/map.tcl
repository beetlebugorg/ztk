# The map of a trail, drawn into a photo for the image view of its form:
# the height of a made-up land as bands of color with contour lines, a
# lake where the land is low, and the trail with a pin at each end. The
# land comes from a few hills, so each trail gets the same land.
namespace eval trailmap {
    # x y radius height of each hill, in units of the map (0 to 1).
    variable hills {
        {0.25 0.35 0.22 0.9} {0.7 0.3 0.25 1.0} {0.55 0.75 0.2 0.7}
        {0.9 0.8 0.18 0.5} {0.1 0.85 0.15 -0.6}
    }
    proc height {x y} {
        variable hills
        set h 0.15
        foreach hill $hills {
            lassign $hill hx hy r a
            set dx [expr {$x - $hx}]
            set dy [expr {$y - $hy}]
            set h [expr {$h + $a * exp(-($dx*$dx + $dy*$dy) / ($r*$r))}]
        }
        return $h
    }
    # The colors of the bands, low to high, for a light and a dark map.
    variable bands {
        light {#d6e8c8 #c9e0b6 #bcd6a5 #b0cc96 #c2c79a #d3c7a2 #e0d2b4 #ece3cf}
        dark  {#24331f #2a3b24 #30432a #374a2f #424a33 #4d4b3a #575244 #625c50}
    }
    # A photo of W by H pixels at the density `density`: the lines and
    # the pins grow with it.
    proc photo {name w h density dark trail} {
        variable bands
        set scheme [expr {$dark ? "dark" : "light"}]
        set colors [dict get $bands $scheme]
        set water [expr {$dark ? "#22405c" : "#a9cbe6"}]
        set line [expr {$dark ? "#7d7560" : "#9c8f6c"}]
        image create photo $name -width $w -height $h -density $density
        set r [expr {max(int($density), 1)}]
        set rows {}
        for {set j 0} {$j < $h} {incr j} {
            set row {}
            set y [expr {double($j) / $h}]
            for {set i 0} {$i < $w} {incr i} {
                set e [expr {[height [expr {double($i) / $w}] $y] * 8}]
                if {$e < 0.6} {
                    lappend row $water
                    continue
                }
                set band [expr {min(int($e), 7)}]
                # A contour line where the height crosses a whole band.
                if {$e - floor($e) < 0.07} {
                    lappend row $line
                } else {
                    lappend row [lindex $colors $band]
                }
            }
            lappend rows $row
        }
        $name put $rows
        # The trail: a dot of 3 pixels at each step along each part, at
        # density 1.
        set color [expr {$dark ? "#ff9f6b" : "#c2410c"}]
        set prev {}
        foreach {px py} $trail {
            set x [expr {$px * $w}]
            set y [expr {$py * $h}]
            if {$prev ne ""} {
                lassign $prev x0 y0
                set n [expr {max(int(hypot($x - $x0, $y - $y0)), 1)}]
                for {set k 0} {$k <= $n} {incr k} {
                    set cx [expr {int($x0 + ($x - $x0) * $k / $n)}]
                    set cy [expr {int($y0 + ($y - $y0) * $k / $n)}]
                    $name put $color -to [expr {$cx - $r}] [expr {$cy - $r}] [expr {$cx + 2 * $r}] [expr {$cy + 2 * $r}]
                }
            }
            set prev [list $x $y]
        }
        # A pin at the start and at the end: a ring of white around a dot.
        foreach {px py} [list [lindex $trail 0] [lindex $trail 1] [lindex $trail end-1] [lindex $trail end]] {
            set cx [expr {int($px * $w)}]
            set cy [expr {int($py * $h)}]
            set out [expr {6 * $r}]
            for {set dy -$out} {$dy <= $out} {incr dy} {
                for {set dx -$out} {$dx <= $out} {incr dx} {
                    set d [expr {hypot($dx, $dy)}]
                    if {$d > $out + 0.3} continue
                    set c [expr {$d > 4 * $r ? "#ffffff" : $color}]
                    $name put $c -to [expr {$cx + $dx}] [expr {$cy + $dy}]
                }
            }
        }
        return $name
    }
}
