# The Workshop of TclOS: the window. Screens: the first-run setup (the
# key and the model), the conversation, the grant of services, the list
# of programs, the code of a program, and the run of a program. One
# screen shows at a time in the window, for a touch panel of 800 by 480.
#
# Run: ztk --allow interp,file,channels,event,package,clock,env main.tcl ?-dir FOLDER?
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop {}
set ::workshop::here [file dirname [file normalize [info script]]]
source [file join $::workshop::here lib load.tcl]

namespace eval ::workshop::ui {
    variable screen ""
    variable grant_vars
    array set grant_vars {}
}

# The store: tclos::store on TclOS, else -dir, else the folder of the
# user on a desktop.
proc ::workshop::ui::dataDir {} {
    if {[info commands ::tclos::store] ne ""} { return -tclos }
    set i [lsearch -exact $::argv -dir]
    if {$i >= 0} { return [lindex $::argv [expr {$i + 1}]] }
    if {[info exists ::env(XDG_DATA_HOME)]} { return [file join $::env(XDG_DATA_HOME) tclos-workshop] }
    if {[info exists ::env(HOME)]} { return [file join $::env(HOME) .local share tclos-workshop] }
    return [file join [pwd] tclos-workshop]
}

proc ::workshop::ui::show {name} {
    variable screen
    if {$screen ne ""} { pack forget .$screen }
    set screen $name
    pack .$name -fill both -expand 1
    if {$name eq "programs"} { fillPrograms }
}

proc ::workshop::ui::build {} {
    wm title . Workshop
    wm minsize . 480 320
    if {[winfo screenwidth .] <= 800} { wm attributes . -fullscreen 1 } else { wm geometry . 800x480 }
    # The look of TclOS is the theme deck. Where the theme is not in the
    # build, the sheet of the Workshop gives a dark look. The style
    # folder is the folder of the first script, so the sheet is read
    # here: the Workshop can start from another script.
    if {"deck" in [ztk::style themes]} {
        ztk::style theme deck
    } else {
        set f [open [file join $::workshop::here workshop.css] r]
        ztk::style add [read $f]
        close $f
    }

    # The first-run setup.
    ttk::frame .setup -padding 24
    ttk::label .setup.t -text "Set up the Workshop" -style Title.TLabel
    ttk::label .setup.kl -text "Key of the API"
    ttk::entry .setup.key -show • -width 40
    ttk::label .setup.ml -text "Model"
    ttk::combobox .setup.model -width 38 -state readonly
    ttk::button .setup.list -text "List the models" -command ::workshop::ui::listModels
    ttk::label .setup.note -text "The key stays in the settings of this device. It is not shown again." -wraplength 600
    ttk::button .setup.save -text Save -command ::workshop::ui::saveSetup -style Accent.TButton
    grid .setup.t - -sticky w -pady {0 16}
    grid .setup.kl .setup.key -sticky w -pady 6
    grid .setup.ml .setup.model -sticky w -pady 6
    grid x .setup.list -sticky w
    grid .setup.note - -sticky w -pady 12
    grid .setup.save - -sticky e
    grid columnconfigure .setup 1 -weight 1
    catch {ztk::keyboard field .setup.key}
    bind .setup.key <Return> ::workshop::ui::saveSetup

    # The conversation.
    ttk::frame .chat -padding 8
    ttk::frame .chat.bar
    ttk::label .chat.bar.t -text Workshop -style Title.TLabel
    ttk::button .chat.bar.programs -text Programs -command {::workshop::ui::show programs}
    ttk::button .chat.bar.settings -text Settings -command {::workshop::ui::show setup}
    ttk::label .chat.bar.voice -style Status.TLabel
    ttk::checkbutton .chat.bar.mute -text Mute -variable ::workshop::ui::muted -command ::workshop::ui::muteChanged
    pack .chat.bar.t -side left
    if {[voiceReady]} { pack .chat.bar.voice .chat.bar.mute -side left -padx {12 0} }
    pack .chat.bar.settings .chat.bar.programs -side right -padx 4
    text .chat.log -wrap word -height 3 -state disabled -yscrollcommand {.chat.sb set}
    ttk::scrollbar .chat.sb -command {.chat.log yview}
    .chat.log tag configure user -foreground #7fb4ff
    .chat.log tag configure status -foreground #9aa3ad
    ttk::label .chat.status -text "" -style Status.TLabel
    ttk::frame .chat.in
    ttk::entry .chat.in.e
    ttk::button .chat.in.send -text Send -command ::workshop::ui::send -style Accent.TButton
    ttk::button .chat.in.cancel -text Cancel -command ::workshop::ui::cancelPending
    pack .chat.in.send -side right -padx {6 0}
    # The microphone: hold it and talk. It shows when the device has
    # the voice service (tclos::voice).
    ttk::button .chat.in.mic -text Talk
    bind .chat.in.mic <ButtonPress-1> ::workshop::ui::voiceStart
    bind .chat.in.mic <ButtonRelease-1> ::workshop::ui::voiceStop
    if {[voiceReady]} { pack .chat.in.mic -side right -padx {6 0} }
    pack .chat.in.e -side left -fill x -expand 1
    bind .chat.in.e <Return> ::workshop::ui::send
    catch {ztk::keyboard field .chat.in.e}
    grid .chat.bar - -sticky we -pady {0 6}
    grid .chat.log .chat.sb -sticky nswe
    grid .chat.status - -sticky we
    grid .chat.in - -sticky we -pady {6 0}
    grid rowconfigure .chat 1 -weight 1
    grid columnconfigure .chat 0 -weight 1

    # The grant of services.
    ttk::frame .grant -padding 24
    ttk::label .grant.t -style Title.TLabel
    ttk::label .grant.what -text "The program asks for these services:"
    ttk::frame .grant.list
    ttk::frame .grant.b
    ttk::button .grant.b.allow -text Allow -command {::workshop::ui::grantDone 1} -style Accent.TButton
    ttk::button .grant.b.deny -text "Deny all" -command {::workshop::ui::grantDone 0}
    pack .grant.b.allow .grant.b.deny -side right -padx 4
    pack .grant.t -anchor w
    pack .grant.what -anchor w -pady 8
    pack .grant.list -anchor w -fill x
    pack .grant.b -side bottom -fill x

    # The list of programs.
    ttk::frame .programs -padding 8
    ttk::frame .programs.bar
    ttk::label .programs.bar.t -text Programs -style Title.TLabel
    ttk::button .programs.bar.back -text Back -command {::workshop::ui::show chat}
    pack .programs.bar.t -side left
    pack .programs.bar.back -side right
    listbox .programs.l -height 8 -exportselection 0
    ttk::frame .programs.b
    foreach {w t c} {run Run runSelected pin "Pin to home" pinSelected boot "Start at boot" bootSelected code Code codeSelected del Delete deleteSelected} {
        ttk::button .programs.b.$w -text $t -command ::workshop::ui::$c
        pack .programs.b.$w -side left -padx 4
    }
    pack .programs.bar -fill x -pady {0 6}
    pack .programs.b -side bottom -fill x -pady {6 0}
    pack .programs.l -fill both -expand 1

    # The code of a program, read only.
    ttk::frame .code -padding 8
    ttk::frame .code.bar
    ttk::label .code.bar.t -style Title.TLabel
    ttk::button .code.bar.back -text Back -command {::workshop::ui::show programs}
    pack .code.bar.t -side left
    pack .code.bar.back -side right
    text .code.t -wrap none -state disabled -font TkFixedFont -yscrollcommand {.code.sb set}
    ttk::scrollbar .code.sb -command {.code.t yview}
    pack .code.bar -fill x -pady {0 6}
    pack .code.sb -side right -fill y
    pack .code.t -fill both -expand 1

    # The run of a program: its display is in the frame .run.host.
    ttk::frame .run
    ttk::frame .run.bar -padding 4
    ttk::label .run.bar.t
    ttk::button .run.bar.stop -text Stop -command ::workshop::ui::stopRun
    pack .run.bar.t -side left
    pack .run.bar.stop -side right
    frame .run.host -container 1 -background black
    pack .run.bar -fill x
    pack .run.host -fill both -expand 1

    bind . <<KeyboardShown>> {::workshop::ui::fitKeyboard %d}
    bind . <<KeyboardHidden>> {::workshop::ui::fitKeyboard 0}
    set ::workshop::session::host .run.host
    set ::workshop::session::view ::workshop::ui::view
    set f [open [file join $::workshop::here services.md] r]
    fconfigure $f -encoding utf-8
    set ::workshop::session::services_md [read $f]
    close $f
}

# Lists the models of the key in the entry or of the saved key, for the
# person to pick one.
proc ::workshop::ui::listModels {} {
    set key [string trim [.setup.key get]]
    if {$key eq ""} { set key [::workshop::store::setting key] }
    if {$key eq ""} { .setup.note configure -text "Type the key first."; return }
    if {[catch {ztcl::ai::models -key $key} names]} {
        .setup.note configure -text "The models cannot be listed: $names"
        return
    }
    .setup.model configure -values $names
    if {[.setup.model get] eq "" && [llength $names]} { .setup.model set [lindex $names 0] }
    .setup.note configure -text "Pick a model, then Save."
}

# The voice of the device (tclos::voice). `listen -command CB` listens
# all the time; `start` and `stop` are a take of push to talk. CB gets:
#   wake            the wake word: the indicator shows "heard"
#   command TEXT    a phrase of the local grammar: the Workshop runs it,
#                   with no model
#   partial TEXT    the text so far, in the entry
#   final TEXT      the request: it goes to the model in listen mode,
#                   and into the entry for a push-to-talk take
#   error MSG
# Only a final text of a request costs a call of the model.
namespace eval ::workshop::ui {
    variable muted 0
    variable take 0
    # The local grammar: a phrase and its command.
    variable grammar {
        programs {::workshop::ui::show programs}
        "show programs" {::workshop::ui::show programs}
        back {::workshop::ui::show chat}
        settings {::workshop::ui::show setup}
        stop {::workshop::ui::stopRun}
        send {::workshop::ui::send}
        mute {set ::workshop::ui::muted 1; ::workshop::ui::muteChanged}
        cancel {::workshop::ui::cancelPending}
    }
    # A spoken request waits this long on the screen, with Cancel,
    # before it goes to the model.
    variable confirm_ms 2000
    variable pending ""
}

# A spoken request shows for confirm_ms with Cancel; a tap of Cancel or
# the word "cancel" drops it, and nothing goes to the model. The text is
# kept nowhere but in the entry until then.
proc ::workshop::ui::hold {} {
    variable pending
    variable confirm_ms
    cancelPending 0
    pack .chat.in.cancel -side right -padx {6 0} -before .chat.in.send
    .chat.status configure -text "Sending in [expr {$confirm_ms / 1000}] s. Tap Cancel or say \"cancel\" to stop it."
    set pending [after $confirm_ms ::workshop::ui::sendPending]
}

proc ::workshop::ui::sendPending {} {
    variable pending ""
    pack forget .chat.in.cancel
    send
}

proc ::workshop::ui::cancelPending {{clear 1}} {
    variable pending
    if {$pending ne ""} { after cancel $pending; set pending "" }
    pack forget .chat.in.cancel
    if {$clear} {
        .chat.in.e delete 0 end
        .chat.status configure -text "Cancelled. Nothing was sent."
        voiceState listening
    }
}

proc ::workshop::ui::voiceReady {} {
    expr {[info commands ::tclos::voice] ne ""}
}

# The indicator: listening, heard, thinking, or muted.
proc ::workshop::ui::voiceState {st} {
    variable muted
    if {![voiceReady]} { return }
    if {$muted} { set st muted }
    .chat.bar.voice configure -text [dict get {listening "● Listening" heard "● Heard" thinking "● Thinking" muted "○ Muted"} $st]
    set ::workshop::ui::voice_state $st
}

proc ::workshop::ui::voiceListen {} {
    if {![voiceReady]} { return }
    if {[catch {tclos::voice listen -command ::workshop::ui::heard} m]} {
        .chat.status configure -text "The microphone does not work: $m"
        return
    }
    voiceState listening
}

proc ::workshop::ui::muteChanged {} {
    variable muted
    # A device that can turn the microphone off does so.
    catch {tclos::voice mute $muted}
    voiceState [expr {$muted ? "muted" : "listening"}]
}

proc ::workshop::ui::voiceStart {} {
    variable take
    if {![voiceReady]} { return }
    set take 1
    .chat.status configure -text "Listening…"
    if {[catch {tclos::voice start -command ::workshop::ui::heard} m]} {
        set take 0
        .chat.status configure -text "The microphone does not work: $m"
    }
}

proc ::workshop::ui::voiceStop {} {
    if {![voiceReady]} { return }
    catch {tclos::voice stop}
}

proc ::workshop::ui::heard {kind {text ""}} {
    variable muted
    variable take
    variable grammar
    if {$muted && !$take} { return }
    switch -- $kind {
        wake { voiceState heard }
        command {
            set phrase [string tolower [string trim $text]]
            if {[dict exists $grammar $phrase]} { uplevel #0 [dict get $grammar $phrase] }
            voiceState listening
        }
        partial {
            voiceState heard
            .chat.in.e delete 0 end
            .chat.in.e insert 0 $text
        }
        final {
            .chat.in.e delete 0 end
            .chat.in.e insert 0 $text
            if {$take} {
                set take 0
                .chat.status configure -text "Read it, then Send."
                voiceState listening
            } elseif {[string tolower [string trim $text]] eq "cancel"} {
                cancelPending
            } else {
                hold
            }
        }
        error {
            set take 0
            .chat.status configure -text "The microphone does not work: $text"
            voiceState listening
        }
    }
}

# The on-screen keyboard covers the bottom of the window. While it
# shows, each screen with an entry gets a bottom pad of the height of
# the keys (<<KeyboardShown>>, %d), so its header stays in view and its
# entry sits above the keys.
proc ::workshop::ui::fitKeyboard {h} {
    foreach s {setup chat} {
        set p [expr {$s eq "setup" ? 24 : 8}]
        .$s configure -padding [list $p $p $p [expr {$p + $h}]]
    }
}

proc ::workshop::ui::saveSetup {} {
    set key [string trim [.setup.key get]]
    set model [string trim [.setup.model get]]
    if {$key ne ""} { ::workshop::store::setSettings key $key }
    if {$model ne ""} { ::workshop::store::setSettings model $model }
    # The key leaves the entry at once.
    .setup.key delete 0 end
    if {[::workshop::store::setting key] eq ""} {
        .setup.note configure -text "Type the key of the API."
        focus .setup.key
        return
    }
    if {[::workshop::store::setting model] eq ""} {
        # The first run: a key with no model lists the models at once.
        listModels
        return
    }
    .setup.note configure -text "A key is set. Type a new key to change it."
    set first [expr {[.chat.log count -chars 1.0 end] <= 1}]
    show chat
    if {$first} { greet }
}

# The first words of the conversation.
proc ::workshop::ui::greet {} {
    log "What do you want to build?\n" status
    .chat.status configure -text "Type a request, or say it."
    focus .chat.in.e
}

proc ::workshop::ui::log {text {tag ""}} {
    .chat.log configure -state normal
    .chat.log insert end $text $tag
    .chat.log configure -state disabled
    .chat.log see end
}

proc ::workshop::ui::send {} {
    set t [string trim [.chat.in.e get]]
    if {$t eq "" || $::workshop::session::busy} { return }
    .chat.in.e delete 0 end
    log "\n$t\n" user
    ::workshop::session::ask $t
}

# The callbacks of the session.
proc ::workshop::ui::view {kind args} {
    switch -- $kind {
        chunk { log [lindex $args 0] }
        answer { log "\n" }
        status {
            .chat.status configure -text [lindex $args 0]
            log "[lindex $args 0]\n" status
            voiceState [expr {$::workshop::session::busy ? "thinking" : "listening"}]
        }
        grant { grantShow {*}$args }
        ran {
            lassign $args name n how msg
            if {$how eq "error"} { show chat; log "Version $n of $name failed: $msg\n" status }
        }
    }
    if {$kind eq "status" && [string match Running* [lindex $args 0]]} {
        .run.bar.t configure -text [lindex $args 0]
        show run
    }
}

proc ::workshop::ui::grantShow {name services} {
    variable grant_vars
    array unset grant_vars
    .grant.t configure -text "Grant the services of $name"
    foreach w [winfo children .grant.list] { destroy $w }
    set i 0
    foreach s $services {
        set grant_vars($s) 1
        ttk::checkbutton .grant.list.c$i -text $s -variable ::workshop::ui::grant_vars($s)
        pack .grant.list.c$i -anchor w -pady 4
        incr i
    }
    set ::workshop::ui::grant_name $name
    show grant
}

proc ::workshop::ui::grantDone {allow} {
    variable grant_vars
    set answers {}
    foreach s [array names grant_vars] { dict set answers $s [expr {$allow && $grant_vars($s)}] }
    show chat
    ::workshop::session::granted $::workshop::ui::grant_name $answers
}

proc ::workshop::ui::selected {} {
    set i [.programs.l curselection]
    if {$i eq ""} { return "" }
    return [lindex [.programs.l get $i] 0]
}

proc ::workshop::ui::fillPrograms {} {
    # The selection stays on its program.
    set keep [selected]
    .programs.l delete 0 end
    set boot [::workshop::store::setting boot]
    foreach n [::workshop::store::programs] {
        set marks {}
        if {[::workshop::store::state $n pinned] eq 1} { lappend marks pinned }
        if {$n eq $boot} { lappend marks "starts at boot" }
        if {[::workshop::store::good $n] eq ""} { lappend marks "on trial" }
        .programs.l insert end [string trim "$n  [join $marks {, }]"]
        if {$n eq $keep} { .programs.l selection set end }
    }
}

proc ::workshop::ui::runSelected {} {
    set n [selected]
    if {$n eq ""} { return }
    set v [::workshop::store::good $n]
    if {$v eq ""} { set v [::workshop::store::state $n trial] }
    .run.bar.t configure -text "$n, version $v"
    show run
    ::workshop::run::start $n $v .run.host ::workshop::ui::ranDirect
}

proc ::workshop::ui::ranDirect {how name n args} {
    if {$how eq "error"} { show programs; tk_messageBox -parent . -title Workshop -message "$name failed: [lindex $args 0]" }
}

proc ::workshop::ui::stopRun {} {
    ::workshop::run::stop
    show programs
}

proc ::workshop::ui::pinSelected {} {
    set n [selected]
    if {$n eq ""} { return }
    ::workshop::store::setState $n pinned [expr {[::workshop::store::state $n pinned] ne 1}]
    fillPrograms
}

proc ::workshop::ui::bootSelected {} {
    set n [selected]
    if {$n eq ""} { return }
    ::workshop::store::setSettings boot [expr {[::workshop::store::setting boot] eq $n ? "" : $n}]
    fillPrograms
}

proc ::workshop::ui::codeSelected {} {
    set n [selected]
    if {$n eq ""} { return }
    set v [::workshop::store::good $n]
    if {$v eq ""} { set v [::workshop::store::state $n trial] }
    set main [dict get [::workshop::store::version $n $v] main]
    .code.bar.t configure -text "$n, version $v"
    .code.t configure -state normal
    .code.t delete 1.0 end
    .code.t insert end $main
    .code.t configure -state disabled
    show code
}

proc ::workshop::ui::deleteSelected {} {
    set n [selected]
    if {$n eq ""} { return }
    if {[tk_messageBox -parent . -type yesno -icon warning -title Workshop -message "Delete $n and all its versions?"] ne "yes"} { return }
    ::workshop::store::delete $n
    fillPrograms
}

::workshop::store::init [::workshop::ui::dataDir]
::workshop::ui::build
if {[::workshop::store::configured]} {
    ::workshop::ui::show chat
    ::workshop::ui::greet
} else {
    ::workshop::ui::show setup
    focus .setup.key
}
::workshop::ui::voiceListen
