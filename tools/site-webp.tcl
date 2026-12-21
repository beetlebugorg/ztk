# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Gives each picture of a built site a lossless WebP beside its PNG
# (ztk#1448). For each file NAME.png under OUT it writes NAME.webp with
# `photo write -format webp` of ztk: the same pixels, the same bytes on
# each run. Then in each page it adds a WebP source before each source
# and each img of a <picture> whose PNG is in OUT:
#
#   <picture><source media=M srcset=D.png><img src=L.png></picture>
#
# becomes
#
#   <picture><source media=M type="image/webp" srcset=D.webp>
#   <source media=M srcset=D.png><source type="image/webp" srcset=L.webp>
#   <img src=L.png></picture>
#
# With -no-guide it skips the empty PNGs of a folder guide/, which
# tools/site-prepare.tcl writes on a host with no Chromium. Each other
# empty PNG is an error.
#
# A browser with no WebP takes the PNG. An img outside a <picture> keeps
# its PNG, as a script or a style can work on it.
#
#   ztk --headless --allow file,channels tools/site-webp.tcl ?-no-guide? OUT
#
# It prints the count of pictures and the bytes of the PNG and the WebP.

set noGuide [expr {[lindex $argv 0] eq "-no-guide"}]
if {$noGuide} { set argv [lrange $argv 1 end] }
if {[llength $argv] != 1} {
    puts stderr "usage: site-webp.tcl ?-no-guide? OUT"
    exit 2
}
set out [file normalize [lindex $argv 0]]

# A release of ztk before the encoder has no WebP: the site keeps its PNGs.
image create photo probe -width 1 -height 1
if {[catch {probe data -format webp}]} {
    puts "site-webp: this ztk writes no WebP; the pages keep their PNGs"
    exit
}
image delete probe

proc walk {dir pattern} {
    set found [lsort [glob -nocomplain -types f -directory $dir $pattern]]
    foreach d [lsort [glob -nocomplain -types d -directory $dir *]] {
        lappend found {*}[walk $d $pattern]
    }
    return $found
}

set npng 0
set nskip 0
set pngBytes 0
set webpBytes 0
foreach png [walk $out *.png] {
    if {$noGuide && [file size $png] == 0 && [file tail [file dirname $png]] eq "guide"} {
        incr nskip
        continue
    }
    set webp [file rootname $png].webp
    image create photo pic -file $png
    pic write $webp -format webp
    image delete pic
    incr npng
    incr pngBytes [file size $png]
    incr webpBytes [file size $webp]
}

if {$nskip} { puts "site-webp: skip: no Chromium: $nskip empty pictures of the guide" }

# The file of the URL `url` in the page `page`, or "" for a URL that is
# not a local PNG.
proc local {page url} {
    if {![string match *.png $url] || [regexp {^[a-z]+:|^//} $url]} { return "" }
    if {[string index $url 0] eq "/"} {
        set f [file join $::out [string range $url 1 end]]
    } else {
        set f [file join [file dirname $page] $url]
    }
    return [file normalize $f]
}

# A tag of a <picture> with a WebP source before it, when its PNG has one.
proc withWebp {page tag} {
    if {[regexp {type="image/webp"} $tag]} { return $tag }
    if {[string match <source* $tag]} {
        if {![regexp {srcset="([^"]+)"} $tag -> url]} { return $tag }
        set media ""
        regexp {media="([^"]*)"} $tag -> media
    } else {
        if {![regexp {src="([^"]+)"} $tag -> url]} { return $tag }
        set media ""
    }
    set f [local $page $url]
    if {$f eq "" || ![file exists [file rootname $f].webp]} { return $tag }
    set src "<source"
    if {$media ne ""} { append src " media=\"$media\"" }
    append src " type=\"image/webp\" srcset=\"[file rootname $url].webp\">"
    return $src$tag
}

set npages 0
set nsources 0
foreach page [walk $out *.html] {
    set f [open $page r]
    fconfigure $f -encoding utf-8
    set html [read $f]
    close $f
    set new ""
    set pos 0
    # The first quantifier of an ARE sets its greed: .*? keeps each match
    # to one <picture>.
    foreach {m} [regexp -all -inline -indices {<picture.*?>.*?</picture>} $html] {
        lassign $m a b
        append new [string range $html $pos [expr {$a - 1}]]
        set pic [string range $html $a $b]
        set done ""
        set p 0
        foreach t [regexp -all -inline -indices {<(?:source|img)\s[^>]*>} $pic] {
            lassign $t ta tb
            append done [string range $pic $p [expr {$ta - 1}]]
            set tag [string range $pic $ta $tb]
            set w [withWebp $page $tag]
            if {$w ne $tag} { incr nsources }
            append done $w
            set p [expr {$tb + 1}]
        }
        append done [string range $pic $p end]
        append new $done
        set pos [expr {$b + 1}]
    }
    append new [string range $html $pos end]
    if {$new ne $html} {
        set f [open $page w]
        fconfigure $f -encoding utf-8 -translation lf
        puts -nonewline $f $new
        close $f
        incr npages
    }
}
puts "site-webp: $npng pictures, PNG $pngBytes bytes, WebP $webpBytes bytes; $nsources WebP sources in $npages pages"
exit
