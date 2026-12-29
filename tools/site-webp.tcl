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
# A browser with no WebP takes the PNG. An img outside a <picture> keeps
# its PNG, as a script or a style can work on it.
#
#   ztk --headless --allow file,channels,env tools/site-webp.tcl OUT ?-jobs N?
#
# With -jobs N and the capability exec, N processes encode the pictures: the
# tool starts itself N - 1 times with `-share K/N`, and share K has each
# N-th picture. Only the first process changes the pages, after each share
# ended well.
#
# It prints the count of pictures and the bytes of the PNG and the WebP.
#
# With SITE_WEBP_CACHE=DIR in the environment, the WebP of each picture
# is kept in DIR under the SHA-256 of its PNG and of the encoder, and a
# later run copies it from there: a site build encodes only the pictures
# that changed. The hash of the encoder is the one of the WebP of a fixed
# picture, so a cache of an older encoder goes unused.

set jobs 1
set share {}
if {[llength $argv] == 3 && [lindex $argv 1] eq "-jobs"} {
    set jobs [lindex $argv 2]
} elseif {[llength $argv] == 3 && [lindex $argv 1] eq "-share"} {
    set share [split [lindex $argv 2] /]
} elseif {[llength $argv] != 1} {
    puts stderr "usage: site-webp.tcl OUT ?-jobs N?"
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

# The cache of WebP files, or "".
set cache ""
if {[info exists ::env(SITE_WEBP_CACHE)] && $::env(SITE_WEBP_CACHE) ne ""} {
    package require ztcl::crypto
    image create photo probe -width 64 -height 64
    for {set y 0} {$y < 64} {incr y} {
        set row {}
        for {set x 0} {$x < 64} {incr x} {
            lappend row [format #%02x%02x%02x [expr {$x * 4}] [expr {$y * 4}] [expr {($x ^ $y) * 4}]]
        }
        probe put [list $row] -to 0 $y
    }
    binary scan [ztcl::crypto hash sha256 [probe data -format webp]] H16 encoder
    image delete probe
    set cache [file join [file normalize $::env(SITE_WEBP_CACHE)] $encoder]
    file mkdir $cache
}
set nkept 0

proc walk {dir pattern} {
    set found [lsort [glob -nocomplain -types f -directory $dir $pattern]]
    foreach d [lsort [glob -nocomplain -types d -directory $dir *]] {
        lappend found {*}[walk $d $pattern]
    }
    return $found
}

set npng 0
set pngBytes 0
set webpBytes 0
set children {}
for {set k 1} {$k < $jobs} {incr k} {
    lappend children [open |[list [info nameofexecutable] --headless --allow file,channels,env [info script] $out -share $k/$jobs 2>@1] r]
}
lassign [expr {[llength $share] ? $share : [list 0 $jobs]}] mine of
set at -1
foreach png [walk $out *.png] {
    if {[incr at] % $of != $mine} continue
    # An empty file is no picture: site-prepare.tcl writes one at each
    # path of the Ember guide on a host with no guide (SITE_GUIDE=optional,
    # the check of a land). In any other build it is a fault.
    if {[file size $png] == 0} {
        if {[info exists ::env(SITE_GUIDE)] && $::env(SITE_GUIDE) eq "optional"} continue
        puts stderr "site-webp: an empty picture: $png"
        exit 1
    }
    set webp [file rootname $png].webp
    set kept ""
    if {$cache ne ""} {
        set f [open $png rb]
        binary scan [ztcl::crypto hash sha256 [read $f]] H* hash
        close $f
        set kept [file join $cache $hash.webp]
    }
    if {$kept ne "" && [file isfile $kept]} {
        file copy -force $kept $webp
        incr nkept
    } else {
        image create photo pic -file $png
        pic write $webp -format webp
        image delete pic
        # A copy under a new name, then a rename: a process of another
        # build reads no half-written file.
        if {$kept ne ""} {
            set part $kept.$mine.[clock microseconds]
            file copy -force $webp $part
            file rename -force $part $kept
        }
    }
    incr npng
    incr pngBytes [file size $png]
    incr webpBytes [file size $webp]
}

if {[llength $share]} {
    puts "$npng $pngBytes $webpBytes $nkept"
    exit
}
foreach ch $children {
    set text [string trim [read $ch]]
    if {[catch {close $ch} err] || ![regexp {(\d+) (\d+) (\d+) (\d+)(?:\nframes: \d+)?$} $text -> n a b k]} {
        puts stderr "site-webp: a process of -jobs failed: $text"
        exit 1
    }
    incr npng $n
    incr pngBytes $a
    incr webpBytes $b
    incr nkept $k
}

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
puts "site-webp: $npng pictures ($nkept from the cache), PNG $pngBytes bytes, WebP $webpBytes bytes; $nsources WebP sources in $npages pages"
exit
