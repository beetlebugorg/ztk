# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Tests of the cache of tools/site-webp.tcl (SITE_WEBP_CACHE), on a site
# of three pictures in a temp folder:
#
# - with an empty cache, the WebP files are the ones of a run with no
#   cache, and the cache keeps one file for each picture;
# - a second run copies each WebP from the cache, with the same bytes;
# - a picture that changed is encoded again, and its WebP is the new one;
# - with -jobs 2 the counts add up over both processes.
#
#   zig-out/bin/ztk --headless --allow file,channels,env,exec tools/test/site-webp.tcl

set top [file dirname [file dirname [file dirname [file normalize [info script]]]]]
set tool [file join $top tools site-webp.tcl]
set base [expr {[info exists env(TMPDIR)] ? $env(TMPDIR) : [info exists env(TEMP)] ? $env(TEMP) : "/tmp"}]
set tmp [file join $base site-webp-[clock microseconds]]
file mkdir $tmp
set fails 0
set passes 0
proc check {name got want} {
    if {$got ne $want} {puts "FAIL $name: got {$got}, want {$want}"; incr ::fails} else {puts "ok   $name"; incr ::passes}
}

# A picture of N: each pixel has a color of its place and of N.
proc picture {file n} {
    image create photo p -width 24 -height 16
    for {set y 0} {$y < 16} {incr y} {
        set row {}
        for {set x 0} {$x < 24} {incr x} {
            lappend row [format #%02x%02x%02x [expr {($x * 10 + $n) % 256}] [expr {$y * 15}] [expr {($n * 40) % 256}]]
        }
        p put [list $row] -to 0 $y
    }
    p write $file -format png
    image delete p
}

proc slurp {file} {
    set f [open $file rb]
    set b [read $f]
    close $f
    return $b
}

# The WebP files of the site, as a dict of name and bytes.
proc webps {out} {
    set d {}
    foreach f [lsort [glob -nocomplain -directory $out -types f *.webp]] {
        dict set d [file tail $f] [slurp $f]
    }
    return $d
}

# A run of the tool; it returns the count of pictures from the cache.
proc run {out cache args} {
    if {$cache eq ""} {
        unset -nocomplain ::env(SITE_WEBP_CACHE)
    } else {
        set ::env(SITE_WEBP_CACHE) $cache
    }
    foreach f [glob -nocomplain -directory $out *.webp] { file delete $f }
    set text [exec [info nameofexecutable] --headless --allow file,channels,env,exec $::tool $out {*}$args 2>@1]
    if {![regexp {site-webp: (\d+) pictures \((\d+) from the cache\)} $text -> n kept]} {
        error "no count in: $text"
    }
    return $kept
}

set out [file join $tmp out]
set cache [file join $tmp cache]
file mkdir $out
foreach n {1 2 3} { picture [file join $out p$n.png] $n }

run $out ""
set plain [webps $out]
check "a run with no cache writes a WebP for each picture" [dict size $plain] 3

check "with an empty cache, no picture comes from it" [run $out $cache] 0
check "the WebP files are the ones of a run with no cache" [webps $out] $plain
check "the cache keeps one WebP for each picture" \
    [llength [glob -nocomplain -directory $cache */*.webp]] 3

check "a second run copies each picture from the cache" [run $out $cache] 3
check "the WebP files from the cache have the same bytes" [webps $out] $plain

picture [file join $out p2.png] 7
check "a picture that changed is encoded again" [run $out $cache] 2
set changed [webps $out]
run $out ""
check "its WebP is the one of the new picture" $changed [webps $out]

check "with -jobs 2, the counts of both processes add up" [run $out $cache -jobs 2] 3
check "with -jobs 2, the WebP files are the same" [webps $out] $changed

unset -nocomplain env(SITE_WEBP_CACHE)
file delete -force $tmp
puts "site-webp: $passes passed, $fails failed"
exit [expr {$fails > 0}]
