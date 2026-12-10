# The test app of tests/android-snapshot.sh: ztk::snapshot of a native screen
# of ztk::ios (ztk#1571), on Android. A list screen with three rows is the root of
# the window; then `ztk::snapshot .` must give the PNG of the window, with
# the native views, in device pixels. The app prints the checks as
# "ztk-android: ok NAME" or "ztk-android: FAIL NAME: DETAIL", then the PNG as
# lines "ztk-png: BASE64" for the shell, then "ztk-android: ready".
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

proc say {text} { puts "ztk-android: $text"; flush stdout }
set failures 0
proc check {name got want} {
    if {$got ne $want} {
        say "FAIL $name: got {$got}, want {$want}"
        incr ::failures
    } else {
        say "ok $name"
    }
}
proc settle {ms} {
    after $ms {set ::settled 1}
    vwait ::settled
}
# The width and the height of a PNG, from its IHDR chunk.
proc pngSize {data} {
    binary scan $data a8x8II magic w h
    if {$magic ne "\x89PNG\r\n\x1a\n"} { return bad }
    return [list $w $h]
}

oo::class create Fruit {
    superclass ztk::android::ListScreen
    constructor {} { next -title Fruit }
    method rows {section} { return 3 }
    method cell {section row cell} {
        $cell configure -text [lindex {Apple Banana Cherry} $row]
    }
}

# The Tk view alone: the picture of the scene.
label .l -text "Tk only" -font {Helvetica 40}
pack .l -expand 1
settle 800
set tk [binary decode base64 [ztk::snapshot .]]
set fruit [Fruit new]
set nav [ztk::android::NavigationStack new $fruit]
ztk::android::app root $nav
settle 1500
set b64 [ztk::snapshot .]
set png [binary decode base64 $b64]
set size [pngSize $png]
check png [expr {$size ne "bad"}] 1
check differs [expr {$png ne $tk}] 1
say "size [join $size x]"
# The picture of a path other than . stays the Tk scene.
check widget-path [expr {[pngSize [binary decode base64 [ztk::snapshot .l]]] ne "bad"}] 1
for {set i 0} {$i < [string length $b64]} {incr i 76} {
    puts "ztk-png: [string range $b64 $i [expr {$i + 75}]]"
}
say "done $failures failures"
say ready
