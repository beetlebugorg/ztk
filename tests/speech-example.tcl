# SPDX-License-Identifier: BSD-2-Clause
# Checks examples/speech/main.tcl in ztk --headless with a WAV file in
# place of the microphone. main.tcl sources this file with `-test`;
# tests/speech-example.sh runs it with whisper-tiny in a cache of its
# own. The checks follow a user: the search and the chips of the model
# step, a click on a card, the download step of a model in the cache, the
# microphone check, then the key of Dictate, the live text of the WAV
# file, the bars (at about 60 fps in a window), Copy, and Clear. Pictures of the steps
# go to the folder of the option -shots of main.tcl when it is given. The file prints
# one line for each check and exits with 1 when a check fails.

set ::failed 0
fconfigure stdout -buffering line
proc ok {name cond} {
    set v [uplevel 1 [list expr $cond]]
    puts "[expr {$v ? "ok" : "FAIL"}]: $name"
    if {!$v} { set ::failed 1 }
}
proc done {} {
    audio::stop
    puts "speech-example.tcl: [expr {$::failed ? "failed" : "done"}]"
    exit $::failed
}
proc at {w} {
    list [expr {[winfo rootx $w] - [winfo rootx .] + [winfo width $w] / 2}] \
        [expr {[winfo rooty $w] - [winfo rooty .] + [winfo height $w] / 2}]
}
proc click {w} {
    lassign [at $w] x y
    ztk::inject . motion $x $y
    ztk::inject . press 1 $x $y
    ztk::inject . release 1 $x $y
    update
}
# Waits up to MS for the expression COND, with the event loop running.
proc waitFor {cond ms} {
    set end [expr {[clock milliseconds] + $ms}]
    while {![uplevel #0 [list expr $cond]] && [clock milliseconds] < $end} {
        after 20 {set ::tick 1}
        vwait ::tick
    }
    uplevel #0 [list expr $cond]
}
proc shot {name} {
    if {[opt -shots] eq ""} return
    set f [open [file join [opt -shots] $name.png] wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
}
proc cards {} { llength [winfo children .setup.body.pick.list] }
proc search {text} { set ::setup::search $text; update }

# The model step.
update
ok "the first run starts at the model step" {[winfo ismapped .setup.body.pick] && $::setup::current eq "pick"}
ok "the catalog has four cards" {[cards] == 4}
search "base"
ok "the search keeps the matching card" {[cards] == 1 && [.setup.body.pick.list.c0.title cget -text] eq "Whisper Base"}
search "no such model"
ok "a search with no match says so" {[winfo exists .setup.body.pick.list.none]}
search ""
click .setup.body.pick.bar.downloaded
ok "the chip Downloaded keeps the models of the cache" {[cards] == 1 && [.setup.body.pick.list.c0.title cget -text] eq "Whisper Tiny"}
click .setup.body.pick.bar.small
ok "the chip Small keeps the models under 400 MB" {[cards] == 2}
click .setup.body.pick.bar.all
ok "the chip All gives the four cards back" {[cards] == 4}
set tiny ""
foreach c [winfo children .setup.body.pick.list] {
    if {[$c.title cget -text] eq "Whisper Tiny"} { set tiny $c }
}
click $tiny.note
ok "a click on a card chooses its model" {$::setup::model eq "whisper-tiny"}
shot setup-model
click .setup.foot.next

# The download step: the model is in the cache.
ok "the download step follows" {$::setup::current eq "get"}
ok "a model in the cache needs no download" {[.setup.foot.next cget -state] eq "normal" && [.setup.body.get.bar cget -value] == 1000}
ok "the step row marks the model step done" {[.setup.steps.s0.dot cget -text] eq "✓"}
click .setup.foot.next

# The microphone step, with the WAV file.
ok "the microphone step follows" {$::setup::current eq "mic"}
ok "the check hears the voice of the WAV file" [waitFor {$::setup::heard >= 10} 8000]
ok "the check turns green" {[string match "✓*" [.setup.body.mic.check cget -text]]}
ok "the bars move with the voice" {[tcl::mathfunc::max {*}$::wave::heights(.setup.body.mic.wave)] > 8}
shot setup-mic
click .setup.foot.next

# The main screen.
ok "the main screen follows the setup" {[winfo ismapped .main] && $::app::model ne ""}
ok "the settings keep the model and the end of the setup" {$::app::conf(model) eq "whisper-tiny" && $::app::conf(setup) == 1 &&
    [file exists [file join $::app::confDir settings.txt]]}
ok "the model menu lists the model of the cache" {[.main.head.model.m entrycget 0 -label] eq "Whisper Tiny"}
ok "the languages come from the model" {[llength [.main.head.lang cget -values]] > 50}
ok "Copy waits for text" {[.main.foot.copy cget -state] eq "disabled"}

set mods [expr {[tk windowingsystem] eq "aqua" ? 8 : 4}]
focus -force .main.doc.text
ztk::inject . key d -state $mods
update
ok "the key starts the dictation" {$::dictate::state eq "listening" && [.main.live.row.go cget -text] eq "Stop"}
set f0 [wave::frames .main.live.wave]
set t0 [clock milliseconds]
ok "the final text of the WAV file comes in" [waitFor {[string match -nocase "*brown fox*" [dictate::content]]} 60000]
set fps [expr {1000.0 * ([wave::frames .main.live.wave] - $f0) / max(1, [clock milliseconds] - $t0)}]
puts "   bars: [format %.0f $fps] frames a second"
# A headless ztk runs the timers with no wait, so the rate is the
# 60 fps of the timer only in a window. Headless, each bar must draw.
set bars [expr {([clock milliseconds] - $t0) / 40}]
if {$fps > 200} {
    ok "the bars draw a frame for each new bar" {[wave::frames .main.live.wave] - $f0 >= $bars}
} else {
    ok "the bars draw at about 60 frames a second" {$fps > 45 && $fps < 70}
}
shot main-live
ztk::inject . key d -state $mods
update
ok "the key stops the dictation" {$::dictate::state eq "idle" && [.main.live.row.go cget -text] eq "Dictate"}
set text [dictate::content]
puts "   text: $text"
ok "the text has the words of the WAV file" {[string match -nocase "*quick brown fox*lazy dog*" $text]}
ok "no partial text stays after the stop" {[.main.doc.text tag ranges partial] eq ""}
ok "the count of words follows the text" {[.main.foot.count cget -text] eq "[llength $text] words"}
click .main.foot.copy
ok "Copy puts the text on the clipboard" {[clipboard get] eq $text}
shot main-done
click .main.foot.clear
ok "Clear empties the text" {[dictate::content] eq "" && [winfo ismapped .main.doc.empty]}
done
