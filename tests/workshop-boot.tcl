# The first boot of the Workshop at 800 by 480 with the on-screen
# keyboard: no key, the setup, a tap that shows the keys of the screen,
# the key typed into a masked entry, the list of models, a pick, and the first
# question of the conversation. The key never shows on the screen.
# Run: ztk --headless --allow interp,file,channels,event,package,clock,env tests/workshop-boot.tcl
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set here [file dirname [file normalize [info script]]]
set data [file join [pwd] .workshop-boot-[clock clicks]]
set argv [list -dir $data]
wm geometry . 800x480
catch {ztk::keyboard configure -mode on}
set ::workshop_models {model-a model-b}
source [file join $here .. examples workshop main.tcl]
set ::workshop::ai::fake_models $::workshop_models
set fails 0
proc check {name got want} {
    if {$got ne $want} { puts "FAIL $name: got [list $got], want [list $want]"; incr ::fails } else { puts "ok   $name" }
}
proc wait {ms} { after $ms {set ::w 1}; vwait ::w }

update
wait 100
check setup-first $::workshop::ui::screen setup
check key-focus [focus] .setup.key
check model-hidden [winfo ismapped .setup.model] 0
# Bit is on the setup, beside the form, and says hello with no model.
check bit-on-setup [list [winfo ismapped .face] [expr {[winfo rootx .face] < [winfo rootx .setup.form]}]] {1 1}
check bit-talks [expr {[llength $::workshop::face::syl_q] > 0 || $::workshop::face::voice > 0}] 1
# A tap on the key field shows the keys of the screen.
ztk::inject .setup.key press 1 10 10
ztk::inject .setup.key release 1 10 10
update
wait 100
check keyboard-up [dict get [ztk::keyboard state] visible] 1
check bit-with-keys [winfo ismapped .face] 1
check masked [.setup.key cget -show] •
ztk::inject .setup.key text skboot42
update
check typed [string length [.setup.key get]] 8
check key-in-view [expr {[winfo rooty .setup.key] + [winfo height .setup.key] <= 480 - [dict get [ztk::keyboard state] height]}] 1
ztk::inject .setup.key key Return
update
check key-saved [::workshop::store::setting key] skboot42
check key-cleared [.setup.key get] ""
check models-listed [.setup.model cget -values] {model-a model-b}
update
check model-list-shown [list [winfo ismapped .setup.mlist] [.setup.mlist get 0 end]] {1 {model-a model-b}}
check key-row-gone [winfo ismapped .setup.key] 0
check bit-happy $::workshop::face::mood happy
check still-setup $::workshop::ui::screen setup
.setup.model set model-b
.setup.save invoke
update
check chat $::workshop::ui::screen chat
update
# Bit leaves the setup; the chat hides it while the keys are up.
check bit-left-setup [expr {[dict exists [grid info .face] -in] && [dict get [grid info .face] -in] eq ".setup"}] 0
check question [string trim [.chat.log get 1.0 end]] "What do you want to build?"
check entry-focus [focus] .chat.in.e
check no-key-on-screen [string first skboot42 [.chat.log get 1.0 end][.setup.note cget -text][.setup.key get]] -1

file delete -force $data
puts "[expr {$fails ? "FAILED $fails" : "all passed"}]"
exit [expr {$fails > 0}]
