# The app of tests/ios-location.sh: ztcl::location in the iOS Simulator.
# ZTK_LOCATION_TEST of the environment picks the test: `get`, `watch`,
# or `motion`. Each line starts with "location ", and the last one is
# "location: done".
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
label .l -text "location test"
pack .l
proc out {args} {puts "location [join $args]"}
proc show {d} {
    if {[dict exists $d latitude]} {
        out reading [format "%.5f %.5f" [dict get $d latitude] [dict get $d longitude]] accuracy [format %.0f [dict get $d accuracy]]
    } else {
        out {*}$d
    }
}
out status [ztcl::location status]
switch $::env(ZTK_LOCATION_TEST) {
    get {
        ztcl::location get -timeout 10000 -command {apply {d {show $d; set ::done 1}}}
        after 12000 {set ::done 0}
        vwait ::done
    }
    watch {
        set h [ztcl::location watch -command show]
        after 12000 {set ::done 1}
        vwait ::done
        ztcl::location cancel $h
    }
    motion {
        out has [lmap k {accelerometer gyroscope rotation heading} {ztcl::motion has $k}]
        catch {ztcl::motion watch gyroscope -command show} e
        out watch $e
    }
}
puts "location: done"
exit
