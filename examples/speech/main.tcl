# SPDX-License-Identifier: BSD-2-Clause
#! Dictation with ztcl::speech in ztk: speech to text that runs on this
#! computer, with a first-run flow and a live picture of the voice.
#!
#!   setup.tcl      the first run: the model, its download, and a check
#!                  of the microphone
#!   dictate.tcl    the main screen: the Dictate button and its key, the
#!                  live text, Copy and Clear, the model and the language
#!   wave.tcl       the bars that move with the voice, at 60 fps
#!   audio.tcl      the microphone, or a WAV file in its place
#!   models.tcl     the catalog of ztcl::speech as the app shows it
#!   speech.css     the look, on the tokens of Ember
#!
#! This file holds the settings, the model in use, and the switch between
#! the two screens. The settings (the model, the language, the input,
#! and whether the setup is done) are in settings.txt in the folder
#! ztk-speech of the data folder of the user.
#!
#!   ztk --allow audio,mic,socket --net 'allow=huggingface.co:443,*.hf.co:443' main.tcl ?options?
#!
#! -size WxH       The size of the window, 760x640 by default.
#! -scheme NAME    light, dark, or system (the default).
#! -setup          Starts the first run again.
#! -cache DIR      The folder of the models, in place of the cache of
#!                 ztcl::speech.
#! -config DIR     The folder of settings.txt.
#! -wav FILE       Takes the sound from FILE (16-bit PCM, mono, 16 kHz) in
#!                 place of the microphone, at the speed of the audio.
#! -test FILE      Sources FILE after the start (tests/speech-example.tcl).

package require ztcl::speech

proc opt {name {default ""}} {
    set i [lsearch -exact $::argv $name]
    if {$i < 0} { return $default }
    return [lindex $::argv $i+1]
}

set here [file dirname [file normalize [info script]]]
foreach part {models audio wave setup dictate} { source [file join $here $part.tcl] }

namespace eval app {
    variable model ""          ;# the command of the loaded model
    variable confDir [opt -config [file join [file dirname [tk appdata]] ztk-speech]]
    variable conf
    array set conf {model "" language auto device default setup 0}
}

# Cmd-D on macOS, Ctrl+D elsewhere.
proc app::accel {key} {
    expr {[tk windowingsystem] eq "aqua" ? "⌘$key" : "Ctrl+$key"}
}
proc app::mod {} {
    expr {[tk windowingsystem] eq "aqua" ? "Command" : "Control"}
}

proc app::loadConf {} {
    variable confDir
    variable conf
    set f [file join $confDir settings.txt]
    if {![file exists $f]} return
    set ch [open $f]
    set data [read $ch]
    close $ch
    if {[catch {dict size $data}]} return
    foreach key [array names conf] {
        if {[dict exists $data $key]} { set conf($key) [dict get $data $key] }
    }
}

proc app::saveConf {} {
    variable confDir
    variable conf
    file mkdir $confDir
    set ch [open [file join $confDir settings.txt] w]
    puts $ch [array get conf]
    close $ch
}

proc app::loadModel {name} {
    variable model
    variable conf
    if {$model ne ""} { $model close; set model "" }
    set conf(model) $name
    # The model command goes in the global namespace, as each part calls it.
    if {[catch {uplevel #0 [list ztcl::speech load $name]} m]} {
        tk_messageBox -parent . -icon error -title "Dictation" -message "The model $name does not load." -detail $m
        return
    }
    set model $m
    saveConf
}

proc app::showSetup {how} {
    dictate::stop
    pack forget .main
    pack .setup -fill both -expand 1
    setup::show $how
}

proc app::showMain {} {
    variable model
    variable conf
    audio::stop
    pack forget .setup
    pack .main -fill both -expand 1
    if {$model eq "" && $conf(model) ne ""} {
        dictate::setState loading
        update idletasks
        loadModel $conf(model)
    }
    dictate::refresh
    focus .main.doc.text
}

proc app::finishSetup {name} {
    variable model
    variable conf
    set conf(setup) 1
    if {$model eq "" || $conf(model) ne $name} {
        if {$model ne ""} { $model close; set model "" }
        set conf(model) $name
    }
    saveConf
    showMain
}

if {[opt -cache] ne ""} { ztcl::speech cache [opt -cache] }
if {[opt -wav] ne ""} { audio::useWav [opt -wav] }
app::loadConf
ztk::style load [file join $here speech.css]
ztk::style scheme [opt -scheme system]
wm title . "Dictation"
wm geometry . [opt -size 760x640]
wm minsize . 520 520

setup::build .setup
dictate::build .main
bind all <[app::mod]-d> {dictate::toggle; break}
bind all <Escape> {dictate::stop}
wm protocol . WM_DELETE_WINDOW {audio::stop; destroy .}

if {!$app::conf(setup) || "-setup" in $argv || ![models::cached $app::conf(model)]} {
    app::showSetup first
} else {
    app::showMain
}

if {[opt -test] ne ""} { after idle [list source [opt -test]] }
