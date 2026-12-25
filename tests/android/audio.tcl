# The test app of tests/android-audio.sh: `ztcl::audio configure -device
# default` plays in an app of ztk bundle on Android (ztcl#1140). The app
# keeps the capability audio of `--allow`, opens the output of
# AAudio, plays a quiet sine, and checks that the position of the
# engine follows the clock. It prints the checks as "ztk-android: ok NAME"
# or "ztk-android: FAIL NAME: DETAIL", then "ztk-android: ready".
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

check command [llength [info commands ztcl::audio]] 1
set err [catch {ztcl::audio configure -device default} msg]
check open $err 0
if {$err} { say "open: $msg" }
check device [ztcl::audio cget -device] default
set s [ztcl::audio load -wave sine]
set v [ztcl::audio play $s -gain 0.02]
settle 200
set a [dict get [ztcl::audio position] frame]
settle 1000
set b [dict get [ztcl::audio position] frame]
set rate [ztcl::audio cget -rate]
say "frames $a -> $b at $rate Hz"
# One second of frames, with room for the start of the device and the
# time of the event loop.
check advances [expr {$b - $a > $rate * 7 / 10 && $b - $a < $rate * 13 / 10}] 1
ztcl::audio stop $v
ztcl::audio configure -device none
# An alarm has the volume of alarms (ztcl#2668): the output opens again
# with the category alarm, and the test script finds the usage in the
# players of the system. A ztcl with no such category says "alarm skip".
if {[catch {ztcl::audio configure -category alarm -device default} msg]} {
    say "alarm skip: $msg"
} else {
    check alarm-category [ztcl::audio cget -category] alarm
    set v [ztcl::audio play $s -gain 0.02]
    settle 500
    ztcl::audio stop $v
    ztcl::audio configure -device none
    say "alarm played"
}
say "done $failures failures"
say ready
