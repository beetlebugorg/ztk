# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Prints font facts of a TrueType font, for the ztk tests.
#
# Use: tclsh tools/font-oracle.tcl <font file>
#
# Each line is "key value...". The Zig tests compare their parser with it
# (src/tests/text.zig). The reader here is a second, small reader of the
# tables of the font. It gives the same lines as the Python package
# fontTools did for Inter 4.1: the units for each em (upem), the hhea
# numbers, the count of glyphs, the glyph id and the advance of a fixed
# list of characters (char), the count of contours and points of the
# outline of some of them (outline), and the x advance that the `kern`
# feature of GPOS gives for some pairs (kern). It reads glyf outlines,
# the cmap formats 4 and 12, and the GPOS pair lookups (type 2, also in
# an extension lookup, type 9).

set CHARS [list A V a . 1 " " \u00e9 \u20ac]
set PAIRS {AV To LT aa}
set OUTLINES [list A B i \u00e9]

set ch [open [lindex $argv 0] rb]
set data [read $ch]
close $ch

proc u16 {off} {
    global data
    binary scan $data @${off}S v
    return [expr {$v & 0xffff}]
}
proc s16 {off} {
    global data
    binary scan $data @${off}S v
    return $v
}
proc u32 {off} {
    global data
    binary scan $data @${off}I v
    return [expr {$v & 0xffffffff}]
}

# The table directory: tag to offset.
set numTables [u16 4]
for {set i 0} {$i < $numTables} {incr i} {
    set rec [expr {12 + 16 * $i}]
    binary scan $data @${rec}a4 tag
    set table($tag) [u32 [expr {$rec + 8}]]
}
set head $table(head)
set hhea $table(hhea)
set upem [u16 [expr {$head + 18}]]
set locaFormat [s16 [expr {$head + 50}]]
set numGlyphs [u16 [expr {$table(maxp) + 4}]]
set numHMetrics [u16 [expr {$hhea + 34}]]

# The advance of a glyph. A glyph after the last long metric has the
# advance of the last long metric.
proc advance {gid} {
    global table numHMetrics
    if {$gid >= $numHMetrics} {set gid [expr {$numHMetrics - 1}]}
    return [u16 [expr {$table(hmtx) + 4 * $gid}]]
}

# The best cmap subtable, in the order of fontTools getBestCmap.
proc bestCmap {} {
    global table
    set base $table(cmap)
    set n [u16 [expr {$base + 2}]]
    for {set i 0} {$i < $n} {incr i} {
        set r [expr {$base + 4 + 8 * $i}]
        set sub([u16 $r],[u16 [expr {$r + 2}]]) [expr {$base + [u32 [expr {$r + 4}]]}]
    }
    foreach key {3,10 0,6 0,4 3,1 0,3 0,2 0,1 0,0} {
        if {[info exists sub($key)]} {return $sub($key)}
    }
    error "no cmap subtable"
}

# The glyph id of a code point, 0 for none.
proc glyphIndex {sub cp} {
    switch -- [u16 $sub] {
        4 {
            set segX2 [u16 [expr {$sub + 6}]]
            set ends [expr {$sub + 14}]
            set starts [expr {$ends + $segX2 + 2}]
            set deltas [expr {$starts + $segX2}]
            set ranges [expr {$deltas + $segX2}]
            for {set i 0} {$i < $segX2} {incr i 2} {
                if {$cp <= [u16 [expr {$ends + $i}]]} {
                    if {$cp < [u16 [expr {$starts + $i}]]} {return 0}
                    set ro [u16 [expr {$ranges + $i}]]
                    set delta [u16 [expr {$deltas + $i}]]
                    if {$ro == 0} {return [expr {($cp + $delta) & 0xffff}]}
                    set g [u16 [expr {$ranges + $i + $ro + 2 * ($cp - [u16 [expr {$starts + $i}]])}]]
                    if {$g == 0} {return 0}
                    return [expr {($g + $delta) & 0xffff}]
                }
            }
            return 0
        }
        12 {
            set n [u32 [expr {$sub + 12}]]
            for {set i 0} {$i < $n} {incr i} {
                set g [expr {$sub + 16 + 12 * $i}]
                set s [u32 $g]
                set e [u32 [expr {$g + 4}]]
                if {$cp >= $s && $cp <= $e} {return [expr {[u32 [expr {$g + 8}]] + $cp - $s}]}
            }
            return 0
        }
        default {error "cmap format [u16 $sub] is not supported"}
    }
}

# The offset of a glyph in glyf, and its length.
proc glyphRange {gid} {
    global table locaFormat
    if {$locaFormat == 0} {
        set a [expr {2 * [u16 [expr {$table(loca) + 2 * $gid}]]}]
        set b [expr {2 * [u16 [expr {$table(loca) + 2 * $gid + 2}]]}]
    } else {
        set a [u32 [expr {$table(loca) + 4 * $gid}]]
        set b [u32 [expr {$table(loca) + 4 * $gid + 4}]]
    }
    return [list [expr {$table(glyf) + $a}] [expr {$b - $a}]]
}

# The count of contours and points of an outline. A composite glyph has
# the sum of its components.
proc outlineCounts {gid} {
    lassign [glyphRange $gid] off len
    if {$len == 0} {return {0 0}}
    set nc [s16 $off]
    if {$nc >= 0} {
        if {$nc == 0} {return {0 0}}
        return [list $nc [expr {[u16 [expr {$off + 10 + 2 * ($nc - 1)}]] + 1}]]
    }
    set contours 0
    set points 0
    set p [expr {$off + 10}]
    while 1 {
        set flags [u16 $p]
        lassign [outlineCounts [u16 [expr {$p + 2}]]] c n
        incr contours $c
        incr points $n
        incr p [expr {($flags & 1) ? 8 : 6}]
        if {$flags & 0x8} {
            incr p 2
        } elseif {$flags & 0x40} {
            incr p 4
        } elseif {$flags & 0x80} {
            incr p 8
        }
        if {!($flags & 0x20)} break
    }
    return [list $contours $points]
}

# The index of a glyph in a coverage table, or -1.
proc coverageIndex {cov gid} {
    switch -- [u16 $cov] {
        1 {
            set n [u16 [expr {$cov + 2}]]
            for {set i 0} {$i < $n} {incr i} {
                if {[u16 [expr {$cov + 4 + 2 * $i}]] == $gid} {return $i}
            }
        }
        2 {
            set n [u16 [expr {$cov + 2}]]
            for {set i 0} {$i < $n} {incr i} {
                set r [expr {$cov + 4 + 6 * $i}]
                set s [u16 $r]
                if {$gid >= $s && $gid <= [u16 [expr {$r + 2}]]} {
                    return [expr {[u16 [expr {$r + 4}]] + $gid - $s}]
                }
            }
        }
    }
    return -1
}

# The class of a glyph in a class definition table.
proc classOf {def gid} {
    switch -- [u16 $def] {
        1 {
            set start [u16 [expr {$def + 2}]]
            set n [u16 [expr {$def + 4}]]
            if {$gid >= $start && $gid < $start + $n} {
                return [u16 [expr {$def + 6 + 2 * ($gid - $start)}]]
            }
        }
        2 {
            set n [u16 [expr {$def + 2}]]
            for {set i 0} {$i < $n} {incr i} {
                set r [expr {$def + 4 + 6 * $i}]
                if {$gid >= [u16 $r] && $gid <= [u16 [expr {$r + 2}]]} {
                    return [u16 [expr {$r + 4}]]
                }
            }
        }
    }
    return 0
}

proc popcount {n} {
    set c 0
    while {$n} {incr c [expr {$n & 1}]; set n [expr {$n >> 1}]}
    return $c
}

# The size of a value record, and the x advance in it (0 for none).
proc valueSize {fmt} {
    return [expr {2 * [popcount $fmt]}]
}
proc xAdvance {off fmt} {
    if {!($fmt & 4)} {return 0}
    return [s16 [expr {$off + 2 * [popcount [expr {$fmt & 3}]]}]]
}

# The result of a pair subtable for a pair: "" when the subtable has
# no answer, else the x advance of the first glyph.
proc pairKern {st left right} {
    set cov [expr {$st + [u16 [expr {$st + 2}]]}]
    set idx [coverageIndex $cov $left]
    if {$idx < 0} {return ""}
    set f1 [u16 [expr {$st + 4}]]
    set f2 [u16 [expr {$st + 6}]]
    set s1 [valueSize $f1]
    set s2 [valueSize $f2]
    if {[u16 $st] == 1} {
        set ps [expr {$st + [u16 [expr {$st + 10 + 2 * $idx}]]}]
        set n [u16 $ps]
        for {set i 0} {$i < $n} {incr i} {
            set r [expr {$ps + 2 + $i * (2 + $s1 + $s2)}]
            if {[u16 $r] == $right} {return [xAdvance [expr {$r + 2}] $f1]}
        }
        return ""
    }
    # Format 2: the first subtable that covers the glyph decides.
    set c1 [classOf [expr {$st + [u16 [expr {$st + 8}]]}] $left]
    set c2 [classOf [expr {$st + [u16 [expr {$st + 10}]]}] $right]
    set n2 [u16 [expr {$st + 14}]]
    set rec [expr {$st + 16 + ($c1 * $n2 + $c2) * ($s1 + $s2)}]
    return [xAdvance $rec $f1]
}

# The x advance of the first glyph of a pair, from the lookups of the
# kern feature.
proc kerning {left right} {
    global table
    set gpos $table(GPOS)
    set fl [expr {$gpos + [u16 [expr {$gpos + 6}]]}]
    set ll [expr {$gpos + [u16 [expr {$gpos + 8}]]}]
    set lookups {}
    set n [u16 $fl]
    for {set i 0} {$i < $n} {incr i} {
        set r [expr {$fl + 2 + 6 * $i}]
        binary scan $::data @${r}a4 tag
        if {$tag ne "kern"} continue
        set f [expr {$fl + [u16 [expr {$r + 4}]]}]
        set m [u16 [expr {$f + 2}]]
        for {set j 0} {$j < $m} {incr j} {
            lappend lookups [u16 [expr {$f + 4 + 2 * $j}]]
        }
    }
    foreach idx [lsort -integer -unique $lookups] {
        set lk [expr {$ll + [u16 [expr {$ll + 2 + 2 * $idx}]]}]
        set type [u16 $lk]
        set subs [u16 [expr {$lk + 4}]]
        for {set s 0} {$s < $subs} {incr s} {
            set st [expr {$lk + [u16 [expr {$lk + 6 + 2 * $s}]]}]
            set t $type
            if {$type == 9} {
                set t [u16 [expr {$st + 2}]]
                set st [expr {$st + [u32 [expr {$st + 4}]]}]
            }
            if {$t != 2} continue
            set v [pairKern $st $left $right]
            if {$v ne ""} {return $v}
        }
    }
    return 0
}

set sub [bestCmap]
puts "upem $upem"
puts "hhea [s16 [expr {$hhea + 4}]] [s16 [expr {$hhea + 6}]] [s16 [expr {$hhea + 8}]]"
puts "glyphs $numGlyphs"
foreach c $CHARS {
    set cp [scan $c %c]
    set g [glyphIndex $sub $cp]
    puts "char $cp $g [advance $g]"
}
foreach c $OUTLINES {
    set cp [scan $c %c]
    lassign [outlineCounts [glyphIndex $sub $cp]] nc np
    puts "outline $cp $nc $np"
}
foreach pair $PAIRS {
    set l [glyphIndex $sub [scan [string index $pair 0] %c]]
    set r [glyphIndex $sub [scan [string index $pair 1] %c]]
    puts "kern $pair [kerning $l $r]"
}
