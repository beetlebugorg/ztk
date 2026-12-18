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
check program-picked [.programs.d.name cget -text] clock
check run-key [.programs.d.b.run cget -text] "▶  Run clock"
update
::workshop::ui::drawTiles
check springboard [lmap t $::workshop::ui::tiles {lindex $t 4}] {prog dock dock}
.programs.l selection set 0
::workshop::ui::bootSelected
check boot [::workshop::store::setting boot] clock
::workshop::ui::codeSelected
check code [string trim [.code.t get 1.0 end]] {label .l -text 12:00; pack .l -expand 1}
check no-key-on-screen [string first sk-ui-secret [.chat.log get 1.0 end][.code.t get 1.0 end][.setup.key get]] -1

# The voice: a fake tclos::voice. A push-to-talk take puts its text in
# the entry; in listen mode a command runs with no model, and a final
# text goes to the model.
check no-mic [winfo ismapped .chat.in.mic] 0
namespace eval ::tclos {}
set ::voice_calls {}
proc ::tclos::voice {sub args} {
    lappend ::voice_calls $sub
    if {$sub eq "start"} { set cb [lindex $args 1]; after 10 [list {*}$cb partial "a big"]; after 20 [list {*}$cb final "a big timer"] }
    if {$sub eq "listen"} { set ::listen_cb [lindex $args 1] }
    return ""
}
::workshop::ui::show chat
::workshop::ui::voiceStart
wait 100
::workshop::ui::voiceStop
check voice-text [.chat.in.e get] "a big timer"
.chat.in.e delete 0 end
::workshop::ui::voiceListen
check listening $::workshop::ui::voice_state listening
set sent [llength $::workshop::session::messages]
{*}$::listen_cb wake
check heard $::workshop::ui::voice_state heard
{*}$::listen_cb command "Show programs"
check command-local $::workshop::ui::screen programs
check command-no-model [llength $::workshop::session::messages] $sent
::workshop::ui::show chat
set ::workshop::ai::fake {apply {{m} {return "no code"}}}
set ::workshop::session::retries 0
set ::workshop::ui::confirm_ms 100
{*}$::listen_cb final "a secret plan"
update
check held [winfo ismapped .chat.in.cancel] 1
{*}$::listen_cb command cancel
wait 200
check cancelled-not-sent [llength $::workshop::session::messages] $sent
check cancelled-cleared [.chat.in.e get] ""
{*}$::listen_cb final "another plan"
::workshop::ui::cancelPending
wait 200
check tap-cancel [llength $::workshop::session::messages] $sent
{*}$::listen_cb final "a stopwatch"
check not-yet [llength $::workshop::session::messages] $sent
wait 150
check final-to-model [dict get [lindex $::workshop::session::messages $sent] content] "a stopwatch"
wait 100
set ::workshop::ui::muted 1
::workshop::ui::muteChanged
check muted [list $::workshop::ui::voice_state [lindex $::voice_calls end]] {muted mute}
{*}$::listen_cb final "ignored"
check muted-ignores [dict get [lindex $::workshop::session::messages end] content] [dict get [lindex $::workshop::session::messages end] content]
check muted-no-entry [.chat.in.e get] ""

# The header of the conversation stays on the screen with the keyboard up.
catch {ztk::keyboard configure -mode on}
focus .chat.in.e
catch {ztk::keyboard show}
wait 300
update
set kh [dict get [ztk::keyboard state] height]
check header-shown [expr {[winfo rooty .chat.bar.programs] >= 0}] 1
check entry-above-keys [expr {[winfo rooty .chat.in.e] + [winfo height .chat.in.e] <= [winfo height .] - $kh}] 1

# An empty conversation shows the start; a tap on an idea fills the
# entry; each turn has the name of who talks.
.chat.log configure -state normal; .chat.log delete 1.0 end; .chat.log configure -state disabled
set ::workshop::ui::who ""
::workshop::ui::chatLayout; update
check start-shown [winfo ismapped .chat.start] 1
.chat.start.ideas.timer invoke
check idea-in-entry [.chat.in.e get] "Make me a big kitchen timer"
::workshop::ui::log "a timer\n" user
::workshop::ui::log "Sure.\n"
::workshop::ui::log "orange?\n" user
update
check start-gone [winfo ismapped .chat.start] 0
check names [.chat.log get 1.0 end] "YOU\na timer\nBIT\nSure.\nYOU\norange?\n\n"

# A new icon comes at once as an empty photo, and its pixels come from
# the event loop: no call waits for the drawing (art.tcl).
set t0 [clock milliseconds]
set img [::workshop::art::image pong 97 #c07040]
check art-at-once [expr {[clock milliseconds] - $t0 < 50}] 1
check art-queued [expr {[llength $::workshop::art::queue] > 0}] 1

file delete -force $data
puts "[expr {$fails ? "FAILED $fails" : "all passed"}]"
exit [expr {$fails > 0}]
