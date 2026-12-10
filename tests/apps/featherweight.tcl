# Runs Featherweight 0.2.0, a chat window of an agent harness in one Tcl
# file, with no API key and no network, and uses it as a person does:
# the window shows the chat, the debug log, and the input; the command
# /model changes the model in the title; /eval runs Tcl code and the
# debug log shows its result; a message with no API key shows in the chat
# with the error of the missing key. It needs fileutil, json, and sha256
# of Tcllib.
# Use: ztk --headless --windowingsystem x11 --allow package,clock,event,env,exec,interp tests/apps/featherweight.tcl SRC TCLLIB WORK ?SHOTS?
# SRC is the folder of the pinned commit of Featherweight, TCLLIB the
# folder of the pinned release of Tcllib, and WORK an empty folder for
# the state files of the app.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

source [file join [file dirname [info script]] lib.tcl]
lassign $argv src tcllib work app::shots
set argv {}
lappend auto_path [file join $tcllib modules]
unset -nocomplain ::env(OPENROUTER_API_KEY)
cd $work

# The widgets of the app, found by their class and place at run time.
proc widgetOf {class pattern} {
    foreach row [ztk::tree .] {
        lassign $row path c x y w h mapped
        if {$c eq $class && $mapped && [string match $pattern $path]} {return $path}
    }
    return ""
}
# Types a line into the input and clicks the button Send.
proc send {text} {
    set input [widgetOf Text *input*]
    focus $input
    $input insert end $text
    app::click [widgetOf TButton *send*]
    app::settle 500
}

# Featherweight waits in its main procedure until it ends, so the checks
# run from the event loop.
after 1000 {
    app::check [string match "Featherweight - *" [wm title .]] "the title names the app and the model: [wm title .]"
    set chat [widgetOf Text *chat*]
    set log [widgetOf Text *dbg*]
    app::check [expr {$chat ne "" && $log ne "" && [widgetOf Text *input*] ne ""}] "the window shows the chat, the debug log, and the input: $chat $log"
    app::shot . featherweight

    send "/model test/model-x"
    app::check [string match "*test/model-x*" [wm title .]] "/model changes the model in the title: [wm title .]"

    send "/eval expr {6 * 7}"
    app::check [string match "*42*" [$log get 1.0 end]] "/eval shows its result in the debug log"

    send "hello from the test"
    app::settle 1000
    set body [$chat get 1.0 end]
    app::check [string match "*hello from the test*" $body] "the message shows in the chat"
    set all "$body [$log get 1.0 end]"
    app::check [string match "*API_KEY*" $all] "the window shows the error of the missing key"
    app::shot . featherweight-send
    app::noErrors "Featherweight"
    app::done
}
app::try "Featherweight starts" {
    uplevel #0 [list source [file join $src featherweight.tcl]]
    ::featherweight::main featherweight.tcl {}
}
app::done
