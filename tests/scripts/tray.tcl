# The tray test of tests/tray-linux.sh: two tray icons, and a line on
# stdout for each action. The second icon has a menu with a cascade, and
# each entry and `-postcommand` print a line. A change of the tooltip of
# the first icon comes after 300 ms.
# The script ends after 4 seconds.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
image create photo dot -width 4 -height 4
dot put red -to 0 0 4 4
set t [ztk::tray create -image dot -tooltip "first tip" -command {puts "tray %a"; flush stdout}]
puts "tray created $t [ztk::has tray]"
menu .m -tearoff 0 -postcommand {puts "menu post"; flush stdout}
.m add command -label "Say_hi" -underline 0 -accelerator Ctrl+H -command {puts "menu hi"; flush stdout}
.m add checkbutton -label Pause -variable paused
.m add cascade -label More -menu .m.more
menu .m.more -tearoff 0
.m.more add command -label Deep -command {puts "menu deep $paused"; flush stdout}
ztk::tray create -image dot -menu .m
flush stdout
after 300 [list ztk::tray configure $t -tooltip "second tip"]
after 4000 exit
