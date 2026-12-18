# The test of the window of the Workshop (examples/workshop/main.tcl)
# with a fake model: the setup, the conversation, the grant screen, the
# run in the host frame, the list of programs, and the code. The key
# must not show on the screen, and the settings file has the mode 0600.
# Run: ztk --headless --allow interp,file,channels,event,package,clock,env tests/workshop-ui.tcl
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set here [file dirname [file normalize [info script]]]
set data [file join [pwd] .workshop-ui-[clock clicks]]
set argv [list -dir $data]
source [file join $here .. examples workshop main.tcl]
wm geometry . 800x480
set fails 0
proc check {name got want} {
    if {$got ne $want} { puts "FAIL $name: got [list $got], want [list $want]"; incr ::fails } else { puts "ok   $name" }
}
proc wait {ms} { after $ms {set ::w 1}; vwait ::w }

check first-screen $::workshop::ui::screen setup
.setup.key insert 0 sk-ui-secret
::workshop::ui::saveSetup
check needs-model $::workshop::ui::screen setup
set ::workshop::ai::fake_models {model-a model-b}
::workshop::ui::listModels
check models [.setup.model cget -values] {model-a model-b}
.setup.model set model-b
::workshop::ui::saveSetup
check model [::workshop::store::setting model] model-b
check chat $::workshop::ui::screen chat
check key-cleared [.setup.key get] ""
if {$tcl_platform(platform) eq "unix"} { check mode [file attributes [file join $data settings] -permissions] 0o600 }

set ::workshop::ai::fake {apply {{m} {return "Sure.\n```json\n{\"name\":\"clock\",\"services\":{\"display\":{},\"store\":{}}}\n```\n```tcl\nlabel .l -text 12:00; pack .l -expand 1\n```"}}}
set ::workshop::run::trial_ms 200
.chat.in.e insert 0 "a big clock"
::workshop::ui::send
wait 300
check grant-screen $::workshop::ui::screen grant
check grant-list [lsort [array names ::workshop::ui::grant_vars]] {display store}
::workshop::ui::grantDone 1
wait 100
check run-screen $::workshop::ui::screen run
set c [::workshop::run::running]
check child-in-host [$c eval {list [winfo ismapped .l] [winfo width .]}] [list 1 [winfo width .run.host]]
wait 300
check kept [::workshop::store::good clock] 1
::workshop::ui::stopRun
check programs [.programs.l get 0] clock
.programs.l selection set 0
::workshop::ui::bootSelected
check boot [::workshop::store::setting boot] clock
::workshop::ui::codeSelected
check code [string trim [.code.t get 1.0 end]] {label .l -text 12:00; pack .l -expand 1}
check no-key-on-screen [string first sk-ui-secret [.chat.log get 1.0 end][.code.t get 1.0 end][.setup.key get]] -1

file delete -force $data
puts "[expr {$fails ? "FAILED $fails" : "all passed"}]"
exit [expr {$fails > 0}]
