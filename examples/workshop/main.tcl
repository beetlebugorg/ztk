# The Workshop of TclOS: the window. Screens: the first-run setup (the
# key and the model), the conversation, the grant of services, the list
# of programs, the code of a program, and the run of a program. One
# screen shows at a time in the window. The layout fits each size, from
# a phone held upright to a desktop window: the touch panel of TclOS is
# 800 by 480.
#
# Run: ztk --allow interp,file,channels,event,package,clock,env main.tcl ?-dir FOLDER?
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop {}
set ::workshop::here [file dirname [file normalize [info script]]]
source [file join $::workshop::here lib load.tcl]
source [file join $::workshop::here lib face.tcl]

namespace eval ::workshop::ui {
    variable screen ""
    variable grant_vars
    array set grant_vars {}
    # Whether the answer that streams is inside a block of code, and
    # the end of its last line that has no newline yet.
    variable fence 0
    variable kb_h 0
    # The networks of the last scan of the Wi-Fi step.
    variable nets {}
    # The step of the first run whose lamp is on; empty after it.
    variable lamp ""
    # True when the first run started with the Wi-Fi.
    variable wifi_step 0
    variable thinking_lines {"Hmm, let me think…" "Counting braces…" "Reading the manual pages…" "Sketching it out…" "Thinking in Tcl…"}
    variable partial ""
    # What each service of the manifest (services.md) lets a program do.
    variable about {
        display "Draw its window on the screen."
        store "Keep its own files on this device."
        input "Read the keys, the touches, and a gamepad."
        audio.out "Play sound."
        audio.in "Record sound from the microphone or the AUX input."
        net "Reach the hosts that it names on the network."
        bt "Talk to Bluetooth devices."
    }
    # The name of each service for people.
    variable label {
        display Display
        store Files
        input "Keys and touch"
        audio.out Speaker
        audio.in Microphone/AUX
        net Network
        bt Bluetooth
    }
    # The services that reach past the program: the network, the
    # microphone, and devices. Only these are asked; the rest stay in the
    # program's own window and folder, and are granted.
    variable asked {net audio.in bt}
    # The question of each asked service, when it is the only one.
    variable question {
        net "Let %s use the network?"
        audio.in "Let %s use the microphone or AUX in?"
        bt "Let %s talk to Bluetooth devices?"
    }
}

# The store: tclos::store on TclOS, else -dir, else the folder of the
# user on a desktop.
# Marks an entry for the on-screen keyboard. A board where the keyboard
# cannot show is a fault to see, so the error goes to stderr; it names
# only the widget.
proc oskField {w} {
    if {[catch {ztk::keyboard field $w} e]} {
        puts stderr "workshop: ztk::keyboard field $w: $e"
    }
}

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
    variable lamp
    if {$name eq "setup"} {
        grid .setup.kl .setup.key
        if {$lamp eq ""} {
            # Settings, after the first run.
            .setup.t configure -text Settings
            .setup.save configure -text Save
        }
    }
    if {$name ni {setup wifi}} {
        set lamp ""
        ::workshop::face::say ""
    }
    if {$name in {setup wifi}} { setupLayout }
    if {$name eq "chat"} {
        chatLayout
        if {[empty]} { ::workshop::face::say "Hi, I'm Bit. Tell me an idea, and I'll make it a program." }
    }
    if {$name eq "programs" || $name eq "grant"} { grid forget .face }
    if {$name eq "programs"} { place forget .programs.d }
}

# A font of the family of FONT, LINE pixels high, with more options.
proc ::workshop::ui::sized {font px args} {
    if {$font eq ""} { set font TkDefaultFont }
    set f [font actual $font]
    dict set f -size -$px
    foreach {k v} $args { dict set f $k $v }
    return $f
}

proc ::workshop::ui::build {} {
    wm title . Workshop
    wm minsize . 320 320
    # The help lines are read at the length of an arm on a small panel.
    set ::workshop::ui::help [sized TkFixedFont 16]
    # A small screen, such as the panel of TclOS or a phone, gets the
    # whole screen; a desktop gets a window of the size of the panel.
    if {[winfo screenwidth .] <= 1024 || [winfo screenheight .] <= 600} {
        wm attributes . -fullscreen 1
    } else {
        wm geometry . 800x480
    }
    # The look of TclOS is the theme deck. workshop.css adds the large
    # targets of a touch panel with the tokens of deck. The style folder
    # is the folder of the first script, so the sheet is read here: the
    # Workshop can start from another script.
    if {"deck" in [ztk::style themes]} { ztk::style theme deck }
    set f [open [file join $::workshop::here workshop.css] r]
    ztk::style add [read $f]
    close $f

    # The first run is a console of three steps, Wi-Fi, key, and model,
    # with a lamp for each. Bit is in its own display beside the step,
    # and says what to do there: the step itself has only a headline,
    # its controls, and one line of status.
    ttk::frame .steps
    foreach {k text} {wifi WI-FI key KEY model MODEL} {
        ttk::label .steps.$k -text "■ $text" -style Step.TLabel
        pack .steps.$k -side left -padx {0 18}
    }

    # Step 1, on the board: the Wi-Fi. No model is reachable before the
    # network, so Bit guides it with lines of its own.
    ::workshop::pairscreen::build .pair
    ttk::frame .wifi -padding {24 20}
    ttk::frame .wifi.form
    ttk::label .wifi.t -text "Connect to Wi-Fi" -style Title.TLabel
    listbox .wifi.list -height 4 -activestyle none -exportselection 0 -borderwidth 0 -highlightthickness 1
    ttk::label .wifi.pl -text PASSWORD -style Caption.TLabel
    ttk::entry .wifi.pw -show • -width 10
    ttk::label .wifi.note -text "" -style Status.TLabel -font $::workshop::ui::help -wraplength 600
    ttk::frame .wifi.keys
    ttk::button .wifi.scan -text "Look again" -command ::workshop::ui::wifiScan
    ttk::button .wifi.join -text "Join  →" -command ::workshop::ui::wifiJoin -style Accent.TButton
    pack .wifi.scan -in .wifi.keys -side left
    pack .wifi.join -in .wifi.keys -side right
    raise .wifi.scan .wifi.keys
    raise .wifi.join .wifi.keys
    grid .wifi.t -in .wifi.form -sticky w -pady {14 10}
    grid .wifi.list -in .wifi.form -sticky we
    grid .wifi.pl -in .wifi.form -sticky w -pady {12 2}
    grid .wifi.pw -in .wifi.form -sticky we
    grid .wifi.note -in .wifi.form -sticky w -pady {8 0}
    grid .wifi.keys -in .wifi.form -sticky we -pady {10 0}
    grid columnconfigure .wifi.form 0 -weight 1
    grid rowconfigure .wifi.form 4 -weight 1
    oskField .wifi.pw
    bind .wifi.pw <Return> ::workshop::ui::wifiJoin
    bind .wifi.list <<ListboxSelect>> ::workshop::ui::wifiPicked

    # Steps 2 and 3: the key, then the model, which shows once the key
    # works. Settings opens the same screen later, with no lamps.
    ttk::frame .setup -padding {24 20}
    ttk::frame .setup.form
    ttk::label .setup.t -text "Add your API key" -style Title.TLabel
    ttk::label .setup.kl -text "API KEY" -style Caption.TLabel
    ttk::entry .setup.key -show • -width 10
    ttk::label .setup.ml -text MODEL -style Caption.TLabel
    ttk::combobox .setup.model -width 10 -state readonly
    # On a touch screen a list is easier than a combobox: the list shows
    # the models, and a tap puts the pick in .setup.model, which keeps
    # the value.
    listbox .setup.mlist -height 4 -activestyle none -exportselection 0 -borderwidth 0 -highlightthickness 1
    bind .setup.mlist <<ListboxSelect>> {
        set i [lindex [.setup.mlist curselection] 0]
        if {$i ne ""} { .setup.model set [.setup.mlist get $i] }
    }
    bind .setup.mlist <Double-1> ::workshop::ui::saveSetup
    ttk::label .setup.note -text "The key stays on this device. I never show it again." -style Status.TLabel -font $::workshop::ui::help -wraplength 600
    ttk::frame .setup.keys
    ttk::button .setup.list -text "List the models" -command ::workshop::ui::listModels
    ttk::button .setup.save -text "Next  →" -command ::workshop::ui::saveSetup -style Accent.TButton
    pack .setup.list -in .setup.keys -side left
    # On TclOS a phone on the same Wi-Fi can type the key.
    ttk::button .setup.phone -text "Type on phone" -command ::workshop::ui::phoneStart
    if {[info commands ::tclos::wifi] ne ""} { pack .setup.phone -in .setup.keys -side left -padx {8 8} }
    pack .setup.save -in .setup.keys -side right
    raise .setup.list .setup.keys
    raise .setup.save .setup.keys
    grid .setup.t -in .setup.form -sticky w -pady {14 10}
    grid .setup.kl -in .setup.form -sticky w -pady {4 2}
    grid .setup.key -in .setup.form -sticky we
    grid .setup.ml -in .setup.form -sticky w -pady {12 2}
    grid .setup.model -in .setup.form -sticky we
    # The list of the models takes the cell of the combobox.
    grid .setup.mlist -in .setup.form -row [dict get [grid info .setup.model] -row] -column 0 -sticky we
    grid remove .setup.mlist
    grid .setup.note -in .setup.form -sticky w -pady {8 0}
    grid .setup.keys -in .setup.form -sticky we -pady {10 0}
    grid columnconfigure .setup.form 0 -weight 1
    grid rowconfigure .setup.form 6 -weight 1
    oskField .setup.key
    bind .setup.key <Return> ::workshop::ui::saveSetup

    # The conversation.
    ttk::frame .chat -padding 8
    ttk::frame .chat.bar
    ttk::label .chat.bar.t -text Workshop -style Title.TLabel
    ttk::button .chat.bar.programs -text Programs -command {::workshop::ui::show programs}
    ttk::button .chat.bar.settings -text Settings -command {::workshop::ui::show setup}
    ttk::label .chat.bar.voice -style Caption.TLabel
    ttk::checkbutton .chat.bar.mute -text Mute -variable ::workshop::ui::muted -command ::workshop::ui::muteChanged -style Toolbutton
    pack .chat.bar.t -side left
    if {[voiceReady]} { pack .chat.bar.voice .chat.bar.mute -side left -padx {12 0} }
    pack .chat.bar.settings .chat.bar.programs -side right -padx 4
    # Bit is one canvas, which the screen that shows goes on grids in
    # its own place: the setup and the conversation.
    ::workshop::face::create .face
    ttk::frame .chat.talk
    text .chat.log -wrap word -height 3 -state disabled -yscrollcommand ::workshop::ui::chatScroll -highlightthickness 0
    ttk::scrollbar .chat.sb -command {.chat.log yview}
    # The bar shows only when the talk is longer than the log. Its place
    # stays as a margin, so the log keeps one width.
    .chat.talk configure -padding [list 0 0 [winfo reqwidth .chat.sb] 0]
    pack .chat.log -in .chat.talk -side left -fill both -expand 1
    raise .chat.log .chat.talk
    raise .chat.sb .chat.talk
    # The log is an LCD window of the theme, dark in each scheme: the
    # lines of the person are in a dimmer amber, the status in grey.
    .chat.log tag configure status -foreground #8f8a80
    .chat.log configure -font TkDefaultFont -padx 8 -pady 6 -spacing1 2 -spacing3 2
    .chat.log tag configure user -foreground #f2ede4 -justify right -rmargin 4 -lmargin1 64 -lmargin2 64
    .chat.log tag configure name-you -foreground #8f8a80 -justify right -rmargin 4 -font {TkDefaultFont 11 bold} -spacing1 14
    .chat.log tag configure name-bit -foreground #ff7a3a -font {TkDefaultFont 11 bold} -spacing1 14
    .chat.log tag configure code -foreground #8f8a80 -font TkFixedFont
    .chat.log tag configure bit -font {TkDefaultFont 20}
    ttk::label .chat.status -text "" -style Status.TLabel -font $::workshop::ui::help -wraplength 600
    # The strip under the talk: the status, and after a failure the
    # buttons Retry and Settings.
    # The start: the question, and ideas that a tap puts in the entry.
    ttk::frame .chat.start
    ttk::label .chat.start.q -text "What do you want to build today?" -style Hero.TLabel -justify center
    ttk::label .chat.start.hint -text "Say it, or type it. A tap on an idea starts you off." -style Status.TLabel -font $::workshop::ui::help -justify center
    ttk::frame .chat.start.ideas
    foreach {n t} {timer "A big kitchen timer" weather "A weather board" game "A game for two" notes "A notes pad"} {
        ttk::button .chat.start.ideas.$n -text $t -style Idea.TButton -command [list ::workshop::ui::idea $t]
    }
    pack .chat.start.q -pady {0 8}
    pack .chat.start.hint -pady {0 24}
    pack .chat.start.ideas
    ttk::frame .chat.strip
    ttk::button .chat.retry -text Retry -command ::workshop::ui::retry -style Accent.TButton
    ttk::button .chat.settings -text Settings -command {::workshop::ui::show setup}
    pack .chat.status -in .chat.strip -side left -fill x -expand 1
    raise .chat.status .chat.strip
    # Bit asks for a service in the talk; these answer it.
    ttk::button .chat.yes -text "Sure" -command {::workshop::ui::askAnswer 1} -style Accent.TButton
    ttk::button .chat.no -text "Not now" -command {::workshop::ui::askAnswer 0}
    ttk::frame .chat.in
    ttk::entry .chat.in.e -placeholder "Tell Bit what to build…"
    ttk::button .chat.in.send -text Send -command ::workshop::ui::send -style Accent.TButton
    ttk::button .chat.in.cancel -text Cancel -command ::workshop::ui::cancelPending
    pack .chat.in.send -side right -padx {6 0}
    # The microphone: hold it and talk. It shows when the device has
    # the voice service (tclos::voice).
    ttk::button .chat.in.mic -text "●  Hold to talk" -style Mic.TButton
    bind .chat.in.mic <ButtonPress-1> ::workshop::ui::voiceStart
    bind .chat.in.mic <ButtonRelease-1> ::workshop::ui::voiceStop
    if {[voiceReady]} { pack .chat.in.mic -side right -padx {6 0} }
    pack .chat.in.e -side left -fill x -expand 1
    bind .chat.in.e <Return> ::workshop::ui::send
    bind .chat.in.e <KeyPress> {+::workshop::face::attend}
    oskField .chat.in.e
    # The place of Bit and of the talk follows the shape of the window
    # (chatLayout).
    grid .chat.bar -row 0 -column 0 -columnspan 2 -sticky we -pady {0 6}
    grid .chat.in -row 4 -column 0 -columnspan 2 -sticky we -pady {6 0}

    # The grant of services.
    ttk::frame .grant -padding 24
    ttk::label .grant.t -style Title.TLabel
    ttk::frame .grant.list
    ttk::label .grant.note -style Status.TLabel -font $::workshop::ui::help -text "Clear a service to deny it. You can run the program again to change this."
    ttk::frame .grant.b
    ttk::button .grant.b.allow -text Allow -command {::workshop::ui::grantDone 1} -style Accent.TButton
    ttk::button .grant.b.deny -text "Deny all" -command {::workshop::ui::grantDone 0}
    pack .grant.b.allow .grant.b.deny -side right -padx 4
    pack .grant.t -anchor w
    pack .grant.b -side bottom -fill x
    pack .grant.list -anchor w -fill x
    pack .grant.note -anchor w -pady 8

    # The list of programs.
    ttk::frame .programs
    listbox .programs.l -height 4 -exportselection 0 -activestyle none
    bind .programs.l <<ListboxSelect>> ::workshop::ui::programButtons
    bind .programs.l <Double-1> ::workshop::ui::runSelected
    # The programs as tiles, each with art made from its name. The
    # listbox holds the order and the selection; the tiles draw it.
    canvas .programs.tiles -highlightthickness 0 -borderwidth 0 -yscrollincrement 8
    bind .programs.tiles <Configure> ::workshop::ui::drawTiles
    bind .programs.tiles <ButtonPress-1> {::workshop::ui::tileTap %x %y}
    bind .programs.tiles <ButtonRelease-1> ::workshop::ui::tileRelease
    # The program that is picked: its name, its state, and its keys.
    ttk::frame .programs.d -padding 20 -style Sheet.TFrame
    ttk::label .programs.d.name -style Hero.TLabel
    ttk::label .programs.d.tag -style Status.TLabel -font $::workshop::ui::help
    ttk::label .programs.d.meta -style Status.TLabel -font $::workshop::ui::help
    ttk::frame .programs.d.b
    foreach {w t c} {run Run runSelected pin "Pin to home" pinSelected boot "Start at boot" bootSelected code Code codeSelected del Delete deleteSelected} {
        ttk::button .programs.d.b.$w -text $t -command ::workshop::ui::$c
    }
    .programs.d.b.run configure -style Accent.TButton
    pack .programs.tiles -fill both -expand 1

    # The code of a program, read only.
    ttk::frame .code -padding 8
    ttk::frame .code.bar
    ttk::label .code.bar.t -style Title.TLabel
    ttk::button .code.bar.back -text Back -command {::workshop::ui::show programs}
    pack .code.bar.t -side left
    pack .code.bar.back -side right
    text .code.t -wrap word -state disabled -font [sized TkFixedFont 19] -yscrollcommand {.code.sb set}
    ttk::scrollbar .code.sb -command {.code.t yview}
    pack .code.bar -fill x -pady {0 6}
    pack .code.sb -side right -fill y
    pack .code.t -fill both -expand 1

    # The run of a program: its display is in the frame .run.host.
    ttk::frame .run
    # The bar and Stop are 44 pixels high: a touch target.
    ttk::frame .run.bar -padding {8 4} -height 56
    ttk::label .run.bar.t -font [sized [ttk::style lookup TLabel -font] 18 -weight bold]
    ttk::button .run.bar.stop -text Stop -command ::workshop::ui::stopRun -padding {24 12}
    pack propagate .run.bar 0
    pack .run.bar.t -side left
    pack .run.bar.stop -side right -ipady 8
    frame .run.host -container 1 -background black
    pack .run.bar -fill x
    pack .run.host -fill both -expand 1

    # The layout follows the size of the window.
    bind . <Configure> {if {"%W" eq "."} { ::workshop::ui::fit %w }}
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
# Sends the last request again after a failure.
proc ::workshop::ui::retry {} {
    pack forget .chat.retry .chat.settings
    .chat.status configure -text ""
    ::workshop::session::again
}

proc ::workshop::ui::listModels {} {
    set key [string trim [.setup.key get]]
    if {$key eq ""} { set key [::workshop::store::setting key] }
    if {$key eq ""} { .setup.note configure -text "Type the key first."; return }
    # The list of the models is the check of the key: Bit says how it
    # went, with lines of its own.
    .setup.note configure -text "Checking the key…"
    ::workshop::face::mood thinking
    update idletasks
    if {[catch {ztcl::ai::models -key $key} names opts]} {
        lassign [::workshop::proto::failure [dict get $opts -errorcode] $names $key] what text
        # The same text as in the chat, with List the models as the retry.
        .setup.note configure -text [string map {"tap Retry" "tap List the models" "Tap Retry" "Tap List the models" "Open Settings and type" "Type"} $text]
        ::workshop::face::mood oops
        ::workshop::face::say [expr {$what eq "key" ? "Hmm, that key doesn't work. Check it and try again." : "I couldn't check the key."}]
        return
    }
    .setup.model configure -values $names
    if {[.setup.model get] eq "" && [llength $names]} { .setup.model set [lindex $names 0] }
    .setup.mlist delete 0 end
    foreach m $names { .setup.mlist insert end $m }
    set i [lsearch -exact $names [.setup.model get]]
    if {$i >= 0} { .setup.mlist selection set $i; .setup.mlist see $i }
    modelRows 1
    .setup.t configure -text "Choose a model"
    .setup.note configure -text "A larger model writes better programs; a smaller one answers faster."
    .setup.save configure -text "Start  →"
    lamps model
    ::workshop::face::mood happy
    ::workshop::face::say "That key works. Which model should I think with?"
}

# Shows the rows of the model, which the first run hides until the key
# works.
proc ::workshop::ui::modelRows {on} {
    foreach w {.setup.ml .setup.model .setup.mlist} {
        if {$on} { grid $w } else { grid remove $w }
    }
    if {$on} { pack .setup.list -in .setup.keys -side left } else { pack forget .setup.list }
    # The list shows the models once they are known; the combobox then
    # only keeps the value.
    if {$on && [.setup.mlist size] > 0} {
        # The key works and is kept: its row goes until Settings opens.
        grid remove .setup.model .setup.kl .setup.key
        pack forget .setup.list
        focus .setup.mlist
    }
    if {$on && [.setup.mlist size] == 0} { grid remove .setup.mlist }
}

# Lights the lamps of the first run: the steps before CUR are done, CUR
# is on, and the rest are off. With no CUR the lamps go.
proc ::workshop::ui::lamps {{cur ""}} {
    variable lamp $cur
    variable wifi_step
    # The Wi-Fi lamp only where the first run had that step.
    if {$wifi_step} { pack .steps.wifi -side left -padx {0 18} -before .steps.key } else { pack forget .steps.wifi }
    set seen 0
    foreach k {wifi key model} {
        if {$k eq $cur} {
            set style StepOn.TLabel
            set seen 1
        } else {
            set style [expr {$seen ? "Step.TLabel" : "StepDone.TLabel"}]
        }
        .steps.$k configure -style $style
    }
    setupLayout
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
    ::workshop::face::mood listening
    ::workshop::face::say "I'm listening."
    if {[catch {tclos::voice start -command ::workshop::ui::heard} m]} {
        set take 0
        .chat.status configure -text "The microphone does not work: $m"
    }
}

# The scroll command of the log: it sets the bar, and shows the bar in
# the margin of .chat.talk only when the talk does not fit.
proc ::workshop::ui::chatScroll {first last} {
    .chat.sb set $first $last
    if {$first > 0 || $last < 1} {
        if {![winfo ismapped .chat.sb] && [winfo manager .chat.sb] eq ""} {
            .chat.talk configure -padding 0
            pack .chat.sb -in .chat.talk -side right -fill y -before .chat.log
        }
    } elseif {[winfo manager .chat.sb] ne ""} {
        pack forget .chat.sb
        .chat.talk configure -padding [list 0 0 [winfo reqwidth .chat.sb] 0]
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
            ::workshop::face::say $text
            .chat.in.e delete 0 end
            .chat.in.e insert 0 $text
        }
        final {
            .chat.in.e delete 0 end
            .chat.in.e insert 0 $text
            ::workshop::face::mood idle
            ::workshop::face::say $text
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
            ::workshop::face::mood oops
            .chat.status configure -text "The microphone does not work: $text"
            voiceState listening
        }
    }
}

# The on-screen keyboard covers the bottom of the window. While it
# shows, each screen with an entry gets a bottom pad of the height of
# the keys (<<KeyboardShown>>, %d), so its header stays in view and its
# entry sits above the keys.
# Fits the screens to a width: the wrap of the long labels, and the
# buttons of the programs in one row, or in rows of two or three on a
# narrow screen.
proc ::workshop::ui::fit {w {force 0}} {
    variable fitted
    if {!$force && [info exists fitted] && $fitted == $w} { return }
    set fitted $w
    set wrap [expr {max(200, $w - 64)}]
    foreach l {.setup.note .grant.note} { $l configure -wraplength $wrap }
    # The status wraps beside Retry and Settings, in the column of the talk.
    set h [winfo height .]
    .chat.status configure -wraplength [expr {max(160, ($w >= $h * 1.3 ? int($w * 0.62) : $w) - 260)}]
    foreach c [winfo children .grant.list] {
        if {[winfo class $c] eq "TLabel"} { $c configure -wraplength [expr {$wrap - 40}] }
    }
    programsLayout
    chatLayout
    setupLayout
}

# Bit at the left of the talk in a wide window, above it in a tall
# one, and away while the keyboard of the screen is up.
proc ::workshop::ui::chatLayout {} {
    variable kb_h
    variable screen
    set w [winfo width .]
    set h [expr {[winfo height .] - $kb_h}]
    grid forget .chat.talk .chat.strip .chat.start
    set here [expr {$screen eq "chat"}]
    if {$here} { grid forget .face }
    foreach i {0 1} { grid columnconfigure .chat $i -weight 0 -minsize 0 }
    foreach i {1 2 3} { grid rowconfigure .chat $i -weight 0 -minsize 0 }
    # A large screen, such as a monitor of 27 inches at 4K, keeps the
    # talk to a width that reads well: the rest is margin on both sides,
    # and the text is larger.
    set big [expr {$w >= 1400 && $h >= 860}]
    set side [expr {$w > 2000 ? ($w - 2000) / 2 : 0}]
    set p [expr {$big ? 24 : 8}]
    .chat configure -padding [list [expr {$p + $side}] $p [expr {$p + $side}] [expr {$p + $kb_h}]]
    .chat.log configure -font [list TkDefaultFont [expr {$big ? 20 : 16}]] -padx [expr {$big ? 20 : 8}]
    set cw [expr {$w - 2 * $side}]
    if {$w >= $h * 1.3} {
        # Bit's display on the left. With the keys up it is narrower and
        # stays beside the talk, so Bit still answers what one types.
        set f [expr {$kb_h > 0 ? 0.26 : ($big ? 0.32 : 0.36)}]
        if {$here} { grid .face -in .chat -row 1 -column 0 -rowspan 3 -sticky nswe -padx [list 0 [expr {$big ? 24 : 8}]] }
        grid .chat.talk -row 1 -column 1 -rowspan 2 -sticky nswe
        grid .chat.strip -row 3 -column 1 -sticky we
        grid columnconfigure .chat 0 -minsize [expr {int($cw * $f)}]
        grid columnconfigure .chat 1 -weight 1
        grid rowconfigure .chat 1 -weight 1
    } else {
        # A tall screen: Bit above the talk, unless the keys leave no room.
        if {$here && $h >= 420} {
            grid .face -in .chat -row 1 -column 0 -columnspan 2 -sticky nswe
            grid rowconfigure .chat 1 -minsize [expr {int($h * ($kb_h > 0 ? 0.2 : 0.28))}]
        }
        grid .chat.talk -row 2 -column 0 -columnspan 2 -sticky nswe
        grid .chat.strip -row 3 -column 0 -columnspan 2 -sticky we
        grid rowconfigure .chat 2 -weight 1
        grid columnconfigure .chat 0 -weight 1
    }
    if {[empty]} {
        set t [grid info .chat.talk]
        grid forget .chat.talk
        grid .chat.start {*}[lrange $t 2 end]
        grid configure .chat.start -sticky {}
        set n [expr {$cw * ($w >= $h * 1.3 ? 0.6 : 1) >= 440 ? 2 : 1}]
        set i 0
        foreach b [winfo children .chat.start.ideas] {
            grid $b -row [expr {$i / $n}] -column [expr {$i % $n}] -sticky we -padx 6 -pady 6
            incr i
        }
        .chat.start.q configure -wraplength [expr {int($cw * ($w >= $h * 1.3 ? 0.55 : 0.9))}]
    }
    # A narrow screen keeps the entry wide: the microphone key is a dot.
    .chat.in.mic configure -text [expr {$cw < 600 ? "●" : "●  Hold to talk"}] -style [expr {$cw < 600 ? "MicDot.TButton" : "Mic.TButton"}]
    raise .face
}

# The setup screen: Bit beside the form on a wide screen, above it on
# a tall one, and not at all when the keyboard leaves too little room.
proc ::workshop::ui::setupLayout {} {
    variable kb_h
    variable screen
    variable lamp
    if {$screen ni {setup wifi}} { return }
    set f .$screen
    set w [winfo width .]
    set h [expr {[winfo height .] - $kb_h}]
    grid forget .face .steps $f.form
    foreach i {0 1 2} {
        grid columnconfigure $f $i -weight 0 -minsize 0
        grid rowconfigure $f $i -weight 0 -minsize 0
    }
    set wide [expr {$w >= $h * 1.3}]
    if {$wide} {
        # Bit's display on the left, the full height; the lamps and the
        # step on the right.
        grid .face -in $f -row 0 -column 0 -rowspan 2 -sticky nswe -padx {0 24}
        if {$lamp ne ""} { grid .steps -in $f -row 0 -column 1 -sticky w }
        grid $f.form -row 1 -column 1 -sticky nswe
        grid columnconfigure $f 0 -minsize [expr {int($w * 0.36)}]
        grid columnconfigure $f 1 -weight 1
        grid rowconfigure $f 1 -weight 1
    } elseif {$h >= 420} {
        grid .face -in $f -row 0 -column 0 -sticky nswe -pady {0 12}
        if {$lamp ne ""} { grid .steps -in $f -row 1 -column 0 -sticky w }
        grid $f.form -row 2 -column 0 -sticky nswe
        grid rowconfigure $f 0 -minsize [expr {int($h * 0.3)}]
        grid rowconfigure $f 2 -weight 1
        grid columnconfigure $f 0 -weight 1
    } else {
        if {$lamp ne ""} { grid .steps -in $f -row 0 -column 0 -sticky w }
        grid $f.form -row 1 -column 0 -sticky nswe
        grid rowconfigure $f 1 -weight 1
        grid columnconfigure $f 0 -weight 1
    }
    # The status wraps in the column of the step.
    set wrap [expr {max(200, ($wide ? int($w * 0.64) - 24 : $w) - 48)}]
    $f.note configure -wraplength $wrap
    raise .face
    raise .steps
}

# The first run: the key and the model.
proc ::workshop::ui::setupStart {} {
    lamps key
    show setup
    if {[::workshop::store::setting model] eq ""} { modelRows 0 }
    ::workshop::face::say "Hi, I'm Bit. I need an API key to think with."
    focus .setup.key
}

# The Wi-Fi step, on a board with tclos::wifi that has no network yet.
# Bit talks through it with its own lines: no model is reachable yet.
proc ::workshop::ui::wifiNeeded {} {
    if {[info commands ::tclos::wifi] eq ""} { return 0 }
    if {[catch {::tclos::wifi status} st]} { return 0 }
    return [expr {[dict get $st state] ne "up"}]
}

proc ::workshop::ui::wifiStart {} {
    variable wifi_step 1
    lamps wifi
    show wifi
    wifiScan 1
}

proc ::workshop::ui::wifiScan {{first 0}} {
    variable nets
    .wifi.note configure -text "Looking for networks…"
    update idletasks
    if {[catch {::tclos::wifi scan} nets]} { set nets {} }
    .wifi.list delete 0 end
    foreach n $nets {
        set bars [expr {[dict get $n rssi] >= -60 ? "strong" : [dict get $n rssi] >= -72 ? "good" : "weak"}]
        .wifi.list insert end "[dict get $n ssid]  ·  $bars[expr {[dict get $n secure] ? "  🔒" : ""}]"
    }
    if {[llength $nets] == 0} {
        .wifi.note configure -text "I see no network. Move closer to the router, then tap Look again."
        ::workshop::face::say "I can't see any network yet."
        return
    }
    .wifi.note configure -text ""
    # The scan is sorted by strength: the first one is picked, and the
    # person still taps Join. Bit never joins by itself.
    .wifi.list selection set 0
    set best "[dict get [lindex $nets 0] ssid] looks strongest."
    ::workshop::face::say [expr {$first ? "Hi, I'm Bit. Let's get this machine online first. $best" : $best}]
    wifiPicked
}

proc ::workshop::ui::wifiPicked {} {
    variable nets
    set i [lindex [.wifi.list curselection] 0]
    if {$i eq "" || $i >= [llength $nets]} { return }
    set secure [dict get [lindex $nets $i] secure]
    .wifi.pw configure -state [expr {$secure ? "normal" : "disabled"}]
    if {$secure} { focus .wifi.pw }
}

proc ::workshop::ui::wifiJoin {} {
    variable nets
    set i [lindex [.wifi.list curselection] 0]
    if {$i eq "" || $i >= [llength $nets]} {
        .wifi.note configure -text "Pick a network first."
        return
    }
    set n [lindex $nets $i]
    set pw [.wifi.pw get]
    if {[dict get $n secure] && $pw eq ""} {
        .wifi.note configure -text "Type the password of [dict get $n ssid] first."
        return
    }
    # The password goes to the board and is kept nowhere here.
    .wifi.pw delete 0 end
    if {[catch {::tclos::wifi join [dict get $n ssid] $pw} err]} {
        .wifi.note configure -text "I couldn't start to join: $err"
        return
    }
    .wifi.join state disabled
    # The keys of the screen go down, so Bit and the progress show.
    focus .wifi
    .wifi.note configure -text "Joining [dict get $n ssid]…"
    ::workshop::face::mood thinking
    ::workshop::face::say "Joining [dict get $n ssid]…"
    after 500 ::workshop::ui::wifiWatch
}

# Follows the join with tclos::wifi status until it is up or failed.
proc ::workshop::ui::wifiWatch {} {
    if {[catch {::tclos::wifi status} st]} { set st {state failed why "no status"} }
    switch -- [dict get $st state] {
        up {
            .wifi.join state !disabled
            ::workshop::face::mood happy
            ::workshop::face::say "We're online. Now I need a key of the API to think with."
            after 1500 ::workshop::ui::setupStartQuiet
        }
        failed {
            .wifi.join state !disabled
            ::workshop::face::mood oops
            set why [expr {[dict exists $st why] ? [dict get $st why] : ""}]
            .wifi.note configure -text "That didn't work[expr {$why ne "" ? ": $why" : ""}]. Check the password and tap Join again."
            ::workshop::face::say "Hmm, that didn't work. Check the password and try again."
            focus .wifi.pw
        }
        default { after 500 ::workshop::ui::wifiWatch }
    }
}

# The setup with a phone (pairscreen.tcl): the board makes its own
# network, and a phone types the home Wi-Fi and the key.
proc ::workshop::ui::pairStart {} {
    variable wifi_step 1
    lamps wifi
    show pair
    ::workshop::pairscreen::start .pair ::workshop::ui::pairDone
}

# The board is online, or the phone setup cannot go on (HOW is screen).
proc ::workshop::ui::pairDone {{how ""}} {
    if {$how eq "screen"} {
        ::workshop::pairscreen::stop
        wifiStart
        return
    }
    ::workshop::face::mood happy
    setupStartQuiet
    # A key from the phone: the models come next, as after Save.
    if {[::workshop::store::setting key] ne "" && [::workshop::store::setting model] eq ""} { listModels }
}

# The key from a phone on the home Wi-Fi (pairscreen.tcl).
proc ::workshop::ui::phoneStart {} {
    show pair
    ::workshop::pairscreen::startHome .pair ::workshop::ui::phoneDone
}

proc ::workshop::ui::phoneDone {{how ""}} {
    ::workshop::pairscreen::stop
    show setup
    if {$how eq "screen"} {
        .setup.note configure -text "The phone page could not start. Type the key here."
        return
    }
    .setup.note configure -text "The key came from your phone. It stays on this device."
    if {[::workshop::store::setting model] eq ""} { listModels }
}

proc ::workshop::ui::setupStartQuiet {} {
    lamps key
    show setup
    if {[::workshop::store::setting model] eq ""} { modelRows 0 }
    focus .setup.key
}

proc ::workshop::ui::fitKeyboard {h} {
    variable kb_h $h
    chatLayout
    setupLayout
    foreach s {wifi setup} {
        .$s configure -padding [list 24 24 24 [expr {24 + $h}]]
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
    log "What do you want to build?\n" bit
    .chat.status configure -text "A clock, a game, a drum machine… tell me, or say it."
    focus .chat.in.e
}

# Bit's display shows the first sentence of each reply as it comes.
proc ::workshop::ui::headline {text} {
    variable reply
    if {![info exists reply] || $reply eq "\0"} { return }
    append reply $text
    if {[regexp {^\s*([^\n`]*?[.!?])(\s|$)} $reply - first] || [string length $reply] > 160} {
        if {![info exists first]} { set first "[string range [string trim $reply] 0 120]…" }
        ::workshop::face::say $first
        set reply "\0"
    }
}

proc ::workshop::ui::idea {text} {
    .chat.in.e delete 0 end
    .chat.in.e insert 0 "Make me [string tolower [string index $text 0]][string range $text 1 end]"
    .chat.in.e icursor end
    focus .chat.in.e
}

# The conversation has no line yet: the start shows in place of the talk.
proc ::workshop::ui::empty {} {
    expr {[.chat.log count -chars 1.0 end] <= 1}
}

proc ::workshop::ui::log {text {tag ""}} {
    variable who
    set was [empty]
    # A name over each turn, so one sees at a glance who talks: YOU on
    # the right in white, BIT on the left in amber.
    if {![info exists who]} { set who "" }
    set w [expr {$tag eq "user" ? "you" : ($tag eq "" ? "bit" : $who)}]
    if {$w ne $who && $w ne ""} {
        set who $w
        .chat.log configure -state normal
        .chat.log insert end [expr {$w eq "you" ? "YOU\n" : "BIT\n"}] [list name-$w]
        .chat.log configure -state disabled
    }
    .chat.log configure -state normal
    .chat.log insert end $text $tag
    .chat.log configure -state disabled
    .chat.log see end
    if {$was} { ::workshop::face::say ""; chatLayout }
    # The end stays in view once the talk has its size.
    after idle {catch {.chat.log see end}}
}

# Shows the text of an answer as it streams, with each block of code
# in its place as one line: the code is on the screen of the code.
proc ::workshop::ui::chunk {text} {
    variable fence
    variable partial
    append partial $text
    while {[set i [string first "\n" $partial]] >= 0} {
        set line [string range $partial 0 $i]
        set partial [string range $partial [expr {$i + 1}] end]
        if {[string match "```*" [string trimleft $line]]} {
            if {!$fence} {
                set lang [string trim [string range [string trim $line] 3 end]]
                log [expr {$lang eq "json" ? "· The list of services\n" : "· The code of the program\n"}] code
            }
            set fence [expr {!$fence}]
            continue
        }
        if {!$fence} { log $line }
    }
}

proc ::workshop::ui::send {} {
    set t [string trim [.chat.in.e get]]
    if {$t eq "" || $::workshop::session::busy} { return }
    .chat.in.e delete 0 end
    pack forget .chat.retry .chat.settings
    log "$t\n" user
    variable reply ""
    ::workshop::face::say "Let me think…"
    ::workshop::session::ask $t
}

# The callbacks of the session.
proc ::workshop::ui::view {kind args} {
    switch -- $kind {
        chunk { ::workshop::face::talk [lindex $args 0]; chunk [lindex $args 0]; headline [lindex $args 0] }
        answer { chunk "\n"; set ::workshop::ui::fence 0; set ::workshop::ui::partial "" }
        status {
            set say [voice [lindex $args 0]]
            .chat.status configure -text ""
            if {$say ne ""} { log "$say\n" status }
            voiceState [expr {$::workshop::session::busy ? "thinking" : "listening"}]
        }
        grant { grantShow {*}$args }
        failure {
            lassign $args what text
            ::workshop::face::mood oops
            log "$text\n" status
            .chat.status configure -text $text
            set ::workshop::ui::failed $what
            pack .chat.retry -in .chat.strip -side right -padx {6 0} -before .chat.status
            raise .chat.retry .chat.strip
            if {$what eq "key"} {
                pack .chat.settings -in .chat.strip -side right -padx {6 0} -before .chat.status
                raise .chat.settings .chat.strip
            }
        }
        ran {
            lassign $args name n how msg
            if {$how eq "error"} {
                show chat
                ::workshop::face::mood oops
                log "Oops, $name broke: $msg\n" status
            }
        }
    }
    if {$kind eq "status" && [string match Running* [lindex $args 0]]} {
        .run.bar.t configure -text [lindex $args 0]
        show run
    }
}

# Says a line of the session in the voice of Bit, and sets its mood.
proc ::workshop::ui::voice {line} {
    variable thinking_lines
    switch -glob -- $line {
        "The model is writing*" {
            ::workshop::face::mood thinking
            return [lindex $thinking_lines [expr {int(rand() * [llength $thinking_lines])}]]
        }
        "Running *" {
            regexp {^Running (\S+), version (\d+)} $line - name n
            ::workshop::face::mood idle
            return "Let me try $name…"
        }
        "* works and is kept." {
            ::workshop::face::mood happy
            regexp {^(\S+) version (\d+)} $line - name n
            return "It works! I kept $name, version $n."
        }
        "*still fails after*" {
            ::workshop::face::mood oops
            return "I could not make it work after a few tries. Can you say it another way?"
        }
        "The model did not answer*" {
            ::workshop::face::mood oops
            return "I can't reach my model right now[string range $line [string length "The model did not answer"] end]"
        }
    }
    ::workshop::face::mood idle
    return $line
}

# The line under an asked service: the reason that the program gives in
# its manifest, else what the service lets it do. The network adds its
# hosts.
proc ::workshop::ui::reason {s spec} {
    set d [expr {[dict exists $spec $s] ? [dict get $spec $s] : {}}]
    set why [expr {[catch {dict get $d why} w] || $w eq "" ? [dict get $::workshop::ui::about $s] : $w}]
    if {$s eq "net" && ![catch {dict get $d hosts} h] && [llength $h]} {
        append why "\n[join $h {, }]"
    }
    return $why
}

# What Bit says to ask for a service: the reason of the program, then
# what it needs, in the words of a person.
# What a program does with each asked service, as Bit says it.
set ::workshop::ui::need {
    net "go online"
    audio.in "use the microphone or AUX in"
    bt "connect to Bluetooth"
}

# One question for all the asked services: what the program would do
# and why, joined as a person says it. "Get the forecast." in the
# manifest becomes "to get the forecast".
proc ::workshop::ui::askLine {name asks spec} {
    set parts {}
    foreach s $asks {
        set d [expr {[dict exists $spec $s] ? [dict get $spec $s] : {}}]
        set p [dict get $::workshop::ui::need $s]
        if {$s eq "net" && ![catch {dict get $d hosts} h] && [llength $h]} {
            append p " ([join $h {, }])"
        }
        if {![catch {dict get $d why} w] && [set w [string trim [string trimright [string trim $w] .]]] ne ""} {
            append p " to [string tolower [string index $w 0]][string range $w 1 end]"
        }
        lappend parts $p
    }
    if {[llength $parts] > 1} {
        set parts [list [join [lrange $parts 0 end-1] ", "] "and [lindex $parts end]"]
        set parts [join $parts [expr {[llength $asks] > 2 ? ", " : " "}]]
    }
    return "[string toupper [string index $name 0]][string range $name 1 end] would like to [join $parts]. Okay?"
}

proc ::workshop::ui::askAnswer {ok} {
    variable grant_vars
    variable asks
    foreach s $asks { set grant_vars($s) $ok }
    pack forget .chat.yes .chat.no
    log "[expr {$ok ? "Sure." : "Not now."}]\n" user
    if {!$ok} { log "No problem. It runs without that.\n" }
    grantDone 1
}

proc ::workshop::ui::grantShow {name services {spec {}}} {
    variable grant_vars
    variable asked
    array unset grant_vars
    set ask {}
    foreach s $services {
        set grant_vars($s) 1
        if {$s in $asked} { lappend ask $s }
    }
    set ::workshop::ui::grant_name $name
    # A program that stays in its window and folder runs at once.
    if {[llength $ask] == 0} {
        grantDone 1
        return
    }
    # Bit asks in the talk, with one question.
    variable asks $ask
    show chat
    ::workshop::face::mood idle
    log "[askLine $name $ask $spec]\n"
    pack .chat.no .chat.yes -in .chat.strip -side right -padx {6 0} -before .chat.status
    raise .chat.no .chat.strip
    raise .chat.yes .chat.strip
}

proc ::workshop::ui::grantDone {allow} {
    variable grant_vars
    set answers {}
    foreach s [array names grant_vars] {
        set ok [expr {$grant_vars($s) && ($allow || $s ni $::workshop::ui::asked)}]
        dict set answers $s $ok
    }
    show chat
    ::workshop::session::granted $::workshop::ui::grant_name $answers
}

proc ::workshop::ui::selected {} {
    set i [.programs.l curselection]
    if {$i eq ""} { return "" }
    return [lindex [.programs.l get $i] end]
}

proc ::workshop::ui::fillPrograms {} {
    # The selection stays on its program.
    set keep [selected]
    .programs.l delete 0 end
    variable names {}
    set boot [::workshop::store::setting boot]
    foreach n [::workshop::store::programs] {
        set marks {}
        if {[::workshop::store::state $n pinned] eq 1} { lappend marks pinned }
        if {$n eq $boot} { lappend marks "starts at boot" }
        if {[::workshop::store::good $n] eq ""} { lappend marks "on trial" }
        # The list has the names; the marks show under the picked one.
        .programs.l insert end "[expr {"pinned" in $marks ? "★ " : ""}]$n"
        lappend names $n [join $marks ", "]
        if {$n eq $keep} { .programs.l selection set end }
    }
    if {[.programs.l size] > 0 && [.programs.l curselection] eq ""} { .programs.l selection set 0 }
    .programs.l configure -height 0
    programsLayout
    programButtons
}

# The list and the picked program: side by side on a wide screen, one
# over the other on a tall one. With no program, the empty state alone.
proc ::workshop::ui::programsLayout {} {
    set f .programs
    pack forget $f.d.name $f.d.tag $f.d.meta $f.d.b
    pack $f.d.name -anchor w
    pack $f.d.tag -anchor w -pady {2 0}
    pack $f.d.meta -anchor w -pady {2 12}
    pack $f.d.b -fill x
    raise $f.d.b
    set bs [winfo children $f.d.b]
    foreach b $bs { grid forget $b }
    set cols [expr {[winfo width .] >= 600 ? 5 : 2}]
    set i 0
    foreach b $bs {
        grid $b -row [expr {$i / $cols}] -column [expr {$i % $cols}] -sticky we -padx 4 -pady 4
        incr i
    }
    for {set c 0} {$c < 5} {incr c} { grid columnconfigure $f.d.b $c -weight [expr {$c < $cols}] -uniform [expr {$c < $cols ? "b" : ""}] }
    drawTiles
}

# The springboard: the whole screen is the home of the programs. A line
# of state at the top (the time and the network), a honeycomb of
# hexagons with the icon of each program and its title under it, and a
# dock at the bottom with Bit, to ask for a new program, and the
# settings. A tap runs a program; a press of half a second opens its
# sheet: the tagline, and the keys to pin, start at boot, see the code,
# or delete.
proc ::workshop::ui::drawTiles {} {
    variable names
    variable tiles {}
    set c .programs.tiles
    $c delete all
    $c configure -background #0c0b0a
    set w [winfo width $c]
    set h [winfo height $c]
    if {$w < 40 || ![info exists names]} { return }
    set big [expr {min($w, $h) >= 900}]
    # A screen past 1080 lines (a 4K screen) scales the whole layout: the
    # icons, the dock, the text, and the gaps.
    set u [expr {max(1.0, min($w, $h) / 1080.0)}]
    # The line of state.
    set fs [expr {round(($big ? 18 : 13) * $u)}]
    $c create text [expr {20 * $u}] [expr {18 * $u}] -anchor w -text [clock format [clock seconds] -format %H:%M] -fill #c9c3b8 -font [list TkDefaultFont $fs bold]
    $c create text [expr {$w - 20 * $u}] [expr {18 * $u}] -anchor e -text "TclOS" -fill #6a655d -font [list TkDefaultFont $fs bold]
    # The dock.
    set dh [expr {round(($big ? 140 : 92) * $u)}]
    set top [expr {round(40 * $u)}]
    set avail [expr {$h - $top - $dh}]
    # The size of an icon: as large as fits, from 64 to 150.
    set n [llength $names]
    set n [expr {$n / 2}]
    set s 56
    foreach try {220 190 160 140 124 108 96 84 72 64 56} {
        set try [expr {round($try * $u)}]
        set cellw [expr {$try * 1.12 + 18 * $u}]
        set cols [expr {max(1, int(($w - 40 * $u) / $cellw))}]
        set rows [HoneyRows $n $cols]
        if {$rows * ($try * 0.9 + 46 * $u) + $try * 0.1 <= $avail - 16 * $u} { set s $try; break }
    }
    set cellw [expr {$s * 1.12 + 18 * $u}]
    set cellh [expr {$s * 0.9 + 46 * $u}]
    # A honeycomb: rows of COLS and of COLS - 1, each in the middle.
    set cols [expr {max(1, int(($w - 40 * $u) / $cellw))}]
    set pick [.programs.l curselection]
    set places {}
    # The honeycomb sits in the middle of the room above the dock.
    set y0 [expr {$top + max(12 * $u, ($avail - [HoneyRows $n $cols] * $cellh - $s * 0.1) / 2.0)}]
    set row 0
    set left $n
    while {$left > 0} {
        set k [expr {min($left, $cols > 1 && $row % 2 ? $cols - 1 : $cols)}]
        set x0 [expr {($w - $k * $cellw) / 2.0}]
        for {set j 0} {$j < $k} {incr j} { lappend places [expr {$x0 + $j * $cellw + ($cellw - $s) / 2.0}] [expr {$y0 + $row * $cellh}] }
        incr left -$k
        incr row
    }
    set i 0
    set clouds {}
    foreach {name marks} $names {
        set look [lookOf $name]
        lassign [lrange $places [expr {2 * $i}] [expr {2 * $i + 1}]] x y
        ::workshop::icon::draw $c $x $y $s $look t$i
        lappend clouds [list [expr {$x + $s / 2.0}] [expr {$y + $s / 2.0}] $s [dict get $look color] $name [dict get $look smoke] $look]
        if {$i == $pick && [winfo ismapped .programs.d]} {
            $c create polygon [Hex [expr {$x + $s / 2.0}] [expr {$y + $s / 2.0}] [expr {$s * 0.64}]] -fill "" -outline [dict get $look color] -width [expr {2 * $u}]
        }
        $c create text [expr {$x + $s / 2.0}] [expr {$y + $s * 1.06 + ($big ? 22 : 14) * $u}] -text [dict get $look title] \
            -fill #e8e4dc -font [list TkDefaultFont [expr {round(($big ? 17 : 13) * $u)}] bold] -width [expr {$cellw - 8 * $u}] -justify center
        if {[string match *pinned* $marks]} {
            set pr [expr {max(4, $s * 0.05)}]
            $c create oval [expr {$x + $s - $pr}] [expr {$y - $pr}] [expr {$x + $s + $pr}] [expr {$y + $pr}] -fill [dict get $look color] -outline #0c0b0a -width 2
        }
        lappend tiles [list [expr {$x - 9 * $u}] $y [expr {$x + $s + 9 * $u}] [expr {$y + $s + 34 * $u}] prog $i]
        incr i
    }
    # The dock: a bar with Bit in the middle and the settings.
    set dy [expr {$h - $dh + 10 * $u}]
    $c create rectangle 0 [expr {$h - $dh}] $w $h -fill #141210 -outline "" -tags dockbg
    $c create line 0 [expr {$h - $dh}] $w [expr {$h - $dh}] -fill #2a2724
    set ds [expr {$dh - 40 * $u}]
    set bx [expr {$w / 2.0 - $ds / 2.0}]
    ::workshop::icon::draw $c $bx $dy $ds [dict create color #ff9a5a art bit icon {
        {line {8 50 20 50 28 30 38 72 48 18 58 80 68 34 76 56 82 50 92 50} {} 5}}] dock
    $c create text [expr {$w / 2.0}] [expr {$dy + $ds + 14 * $u}] -text "Ask Bit" -fill #ffb46e -font [list TkDefaultFont [expr {round(($big ? 15 : 12) * $u)}] bold]
    lappend tiles [list $bx $dy [expr {$bx + $ds}] [expr {$dy + $ds + 24 * $u}] dock bit]
    set gx [expr {$w - 40 * $u - $ds}]
    ::workshop::icon::draw $c $gx $dy $ds [dict create color #8f8a80 art settings icon {
        {circle {50 50 22} {} 7} {circle {50 50 7} {fill #8f8a80} 1}
        {line {50 10 50 24} {} 8} {line {50 76 50 90} {} 8} {line {10 50 24 50} {} 8} {line {76 50 90 50} {} 8}}] dock
    $c create text [expr {$gx + $ds / 2.0}] [expr {$dy + $ds + 14 * $u}] -text Settings -fill #8f8a80 -font [list TkDefaultFont [expr {round(($big ? 15 : 12) * $u)}] bold]
    lappend tiles [list $gx $dy [expr {$gx + $ds}] [expr {$dy + $ds + 24 * $u}] dock settings]
    lappend clouds [list [expr {$w / 2.0}] [expr {$dy + $ds / 2.0}] $ds #ff9a5a bit pulse] \
        [list [expr {$gx + $ds / 2.0}] [expr {$dy + $ds / 2.0}] $ds #8f8a80 settings swirl]
    catch {::workshop::icon::clouds $c $clouds}
    $c lower dockbg
    if {$n == 0} {
        $c create text [expr {$w / 2.0}] [expr {$top + $avail / 2.0 - 14}] -text "No programs yet" -fill #e8e4dc -font [list TkDefaultFont [expr {round(($big ? 40 : 26) * $u)}] bold]
        $c create text [expr {$w / 2.0}] [expr {$top + $avail / 2.0 + 22}] -text "Tap Bit, and say what you want to make." -fill #8f8a80 -font [list TkDefaultFont [expr {round(($big ? 20 : 14) * $u)}]]
    }
}

# The count of rows of a honeycomb of N cells, rows of COLS and COLS - 1.
proc ::workshop::ui::HoneyRows {n cols} {
    set rows 0
    while {$n > 0} {
        incr n [expr {-($cols > 1 && $rows % 2 ? $cols - 1 : $cols)}]
        incr rows
    }
    return $rows
}

proc ::workshop::ui::Hex {cx cy r} {
    set pts {}
    for {set i 0} {$i < 6} {incr i} {
        set a [expr {acos(-1) / 3 * $i + acos(-1) / 6}]
        lappend pts [expr {$cx + $r * cos($a)}] [expr {$cy + $r * sin($a)}]
    }
    return $pts
}

# The look of the good (or trial) version of a program.
proc ::workshop::ui::lookOf {name} {
    set v [::workshop::store::good $name]
    if {$v eq ""} { set v [::workshop::store::state $name trial] }
    set m [dict create name $name]
    catch {set m [dict get [::workshop::store::version $name $v] manifest]}
    if {[catch {dict set m name $name}]} { set m [dict create name $name] }
    ::workshop::icon::look $m
}

# A tap runs the program; a press of half a second opens its sheet.
proc ::workshop::ui::tileTap {x y} {
    variable press
    set hit [TileAt $x $y]
    if {$hit eq ""} { sheet 0; return }
    lassign $hit kind i
    if {$kind eq "dock"} {
        if {$i eq "bit"} { show chat } else { show setup }
        return
    }
    .programs.l selection clear 0 end
    .programs.l selection set $i
    programButtons
    set press [after 500 [list ::workshop::ui::sheet 1]]
}

# A drag is no tap: the program does not run, and the sheet does not open.
proc ::workshop::ui::dragged {} {
    variable press
    if {[info exists press] && $press ne ""} { after cancel $press; set press "" }
}

proc ::workshop::ui::tileRelease {} {
    variable press
    if {![info exists press] || $press eq ""} { return }
    if {[after info $press] ne ""} {
        after cancel $press
        set press ""
        runSelected
    }
    set press ""
}

proc ::workshop::ui::TileAt {x y} {
    variable tiles
    foreach t $tiles {
        lassign $t x0 y0 x1 y1 kind i
        if {$x >= $x0 && $x < $x1 && $y >= $y0 && $y < $y1} { return [list $kind $i] }
    }
    return ""
}

# The sheet of the picked program, over the bottom of the springboard.
proc ::workshop::ui::sheet {on} {
    set f .programs.d
    if {!$on} { place forget $f; drawTiles; return }
    set n [selected]
    if {$n eq ""} { return }
    set look [lookOf $n]
    .programs.d.name configure -text [dict get $look title]
    set t [dict get $look tagline]
    .programs.d.tag configure -text $t
    place $f -in .programs.tiles -relx 0.5 -rely 1 -anchor s -relwidth [expr {[winfo width .] > 900 ? 0.6 : 1}]
    raise $f
    drawTiles
}

# The buttons of a program work when a program is selected.
proc ::workshop::ui::programButtons {} {
    variable names
    set n [selected]
    set st [expr {$n eq "" ? "disabled" : "!disabled"}]
    foreach b [winfo children .programs.d.b] { $b state $st }
    if {$n eq ""} { return }
    set v [::workshop::store::good $n]
    if {$v eq ""} { set v [::workshop::store::state $n trial] }
    set marks [dict get $names $n]
    .programs.d.name configure -text $n
    .programs.d.meta configure -text "Version $v[expr {$marks eq "" ? "" : " · $marks"}]"
    .programs.d.b.run configure -text "▶  Run $n"
    .programs.d.b.pin configure -text [expr {[::workshop::store::state $n pinned] eq 1 ? "Unpin" : "Pin to home"}]
    .programs.d.b.boot configure -text [expr {[::workshop::store::setting boot] eq $n ? "Don't start at boot" : "Start at boot"}]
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
} elseif {[::workshop::ui::wifiNeeded] && [::workshop::pairscreen::available]} {
    ::workshop::ui::pairStart
} elseif {[::workshop::ui::wifiNeeded]} {
    ::workshop::ui::wifiStart
} else {
    ::workshop::ui::setupStart
}
::workshop::ui::voiceListen
