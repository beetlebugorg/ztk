# The test app of tests/android-background.sh: the sound of the audio
# engine goes on in the background in an app of `ztk bundle --background
# audio` (ztcl#1141). It plays a quiet tone for 40 seconds and prints the
# frame of the engine each second as "ztk-android: frame F", after
# "ztk-android: playing".
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

proc say {text} { puts "ztk-android: $text"; flush stdout }
ztcl::audio configure -device default
set s [ztcl::audio load -wave sine -freq 330 -length 40000 -gain 0.02]
ztcl::audio play $s
say playing
proc tick {n} {
    say "frame [dict get [ztcl::audio position] frame]"
    if {$n > 0} { after 1000 [list tick [expr {$n - 1}]] } else { say done }
}
tick 40
