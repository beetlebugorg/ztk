# SPDX-License-Identifier: BSD-2-Clause
#! The first run: three steps, with a row at the top that shows the state
#! of each one (done, current, or still to do).
#!
#!   1 Model        a list of the models, with a search field and the
#!                  chips All, Downloaded, and Small. A card shows the
#!                  size, the speed, the accuracy, and the languages.
#!   2 Download     ztcl::speech fetch into the cache of models, with a
#!                  bar, the bytes, the speed, and the time left. Cancel
#!                  keeps the part file, and the next Download goes on
#!                  from its end. A model in the cache skips the download.
#!   3 Microphone   the live bars of wave.tcl, and a check that turns
#!                  green when the level of a voice comes in. A muted
#!                  input (only zeros) gives the hint of the privacy
#!                  setting of the system.
#!
#! setup::show MODE opens the flow: first (the three steps) or add (the
#! model and its download only, from the model menu of the main screen).
#! At the end it calls app::finishSetup with the name of the model.
#!
#! fetch blocks until the files are in the cache, so its -progress
#! command runs `update`: the window draws the bar and takes the click
#! of Cancel during the download.

namespace eval setup {
    variable mode first
    variable steps {pick get mic}
    variable current pick
    variable model ""        ;# the model of the card that is selected
    variable filter all
    variable search ""
    variable busy 0          ;# 1 during a download
    variable cancel 0
    variable heard 0         ;# blocks with the level of a voice
    variable blocks 0
    variable got             ;# per file: bytes in the cache
    variable started 0
    variable labels {pick Model get Download mic Microphone}
}

proc setup::build {w} {
    variable search
    frame $w
    ztk::class $w add page

    label $w.title -text "Set up dictation"
    ztk::class $w.title add title
    label $w.sub -text "Speech to text that runs on this computer. Nothing you say leaves it."
    ztk::class $w.sub add subtitle
    frame $w.steps
    ztk::class $w.steps add steps
    frame $w.body
    ztk::class $w.body add body
    frame $w.foot
    ztk::class $w.foot add foot
    button $w.foot.back -text "Back" -command [namespace code back]
    button $w.foot.next -text "Continue" -default active -command [namespace code next]
    ztk::class $w.foot.next add primary
    label $w.foot.note -text ""
    ztk::class $w.foot.note add note
    pack $w.foot.next -side right
    pack $w.foot.back -side right -padx {0 8}
    pack $w.foot.note -side left

    grid $w.title -sticky w -padx 32 -pady {28 0}
    grid $w.sub -sticky w -padx 32 -pady {4 16}
    grid $w.steps -sticky ew -padx 32 -pady {0 16}
    grid $w.body -sticky nsew -padx 32
    grid $w.foot -sticky ew -padx 32 -pady {16 24}
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 3 -weight 1

    # Step 1: the models.
    set p [frame $w.body.pick]
    frame $p.bar
    entry $p.bar.search -textvariable [namespace current]::search
    ztk::class $p.bar.search add search
    pack $p.bar.search -side left -fill x -expand 1
    foreach {key text} {all All downloaded Downloaded small Small} {
        button $p.bar.$key -text $text -command [list [namespace current]::setFilter $key]
        ztk::class $p.bar.$key add chip
        pack $p.bar.$key -side left -padx {8 0}
    }
    frame $p.list
    ztk::class $p.list add cards
    pack $p.bar -fill x -pady {0 12}
    pack $p.list -fill both -expand 1
    trace add variable search write [list apply {args { setup::cards }}]

    # Step 2: the download.
    set g [frame $w.body.get]
    ztk::class $g add card
    label $g.name -anchor w
    ztk::class $g.name add card-title
    label $g.size -anchor w
    ztk::class $g.size add card-meta
    ttk::progressbar $g.bar -maximum 1000
    label $g.status -anchor w -justify left
    ztk::class $g.status add status
    frame $g.actions
    button $g.actions.go -text "Download" -command [namespace code download]
    button $g.actions.stop -text "Cancel" -command [list set [namespace current]::cancel 1]
    pack $g.actions.go -side left
    grid $g.name -sticky ew -padx 20 -pady {18 0}
    grid $g.size -sticky ew -padx 20 -pady {2 16}
    grid $g.bar -sticky ew -padx 20
    grid $g.status -sticky ew -padx 20 -pady {8 0}
    grid $g.actions -sticky w -padx 20 -pady {16 20}
    grid columnconfigure $g 0 -weight 1

    # Step 3: the microphone.
    set m [frame $w.body.mic]
    ztk::class $m add card
    label $m.head -text "Check the microphone" -anchor w
    ztk::class $m.head add card-title
    frame $m.row
    label $m.row.l -text "Input"
    ztk::class $m.row.l add card-meta
    ttk::combobox $m.row.input -state readonly -width 28 -textvariable ::app::conf(device)
    bind $m.row.input <<ComboboxSelected>> [namespace code listen]
    pack $m.row.l -side left
    pack $m.row.input -side left -padx {8 0}
    wave::create $m.wave
    label $m.check -anchor w -justify left
    ztk::class $m.check add check
    grid $m.head -sticky ew -padx 20 -pady {18 8}
    grid $m.row -sticky w -padx 20 -pady {0 12}
    grid $m.wave -sticky ew -padx 20
    grid $m.check -sticky ew -padx 20 -pady {12 20}
    grid columnconfigure $m 0 -weight 1
    # The width of the card sets the wrap of its text. The binding is on
    # the card, not on the label: a label that sets its own wrap from its
    # own width would change its size and loop.
    bind $m <Configure> [list [namespace current]::wrap $m.check %w]
    bind $g <Configure> [list [namespace current]::wrap $g.status %w]
    return $w
}

proc setup::wrap {label width} {
    set px [expr {$width - 40}]
    if {$px > 100 && $px != [$label cget -wraplength]} { $label configure -wraplength $px }
}

proc setup::show {how} {
    variable mode $how
    variable steps
    variable model
    set steps [expr {$how eq "first" ? {pick get mic} : {pick get}}]
    set model $::app::conf(model)
    if {$model eq "" || [models::get $model] eq ""} {
        set model [dict get [lindex [models::all] 0] name]
        if {[models::get whisper-base] ne ""} { set model whisper-base }
    }
    go pick
}

# The row of the steps: a number (or a check) and a name for each one.
proc setup::stepper {} {
    variable steps
    variable current
    variable labels
    set w .setup.steps
    foreach c [winfo children $w] { destroy $c }
    set at [lsearch $steps $current]
    set i 0
    foreach s $steps {
        set state [expr {$i < $at ? "done" : ($i == $at ? "current" : "todo")}]
        set f [frame $w.s$i]
        ztk::class $f add step $state
        label $f.dot -text [expr {$state eq "done" ? "✓" : $i + 1}] -width 2
        ztk::class $f.dot add step-dot
        label $f.name -text [dict get $labels $s]
        ztk::class $f.name add step-name
        pack $f.dot $f.name -side left -padx {0 8}
        pack $f -side left
        if {$i < [llength $steps] - 1} {
            frame $w.r$i -height 1 -width 40
            ztk::class $w.r$i add step-rule
            pack $w.r$i -side left -padx {4 12} -fill x -expand 1
        }
        incr i
    }
}

proc setup::go {step} {
    variable current $step
    variable mode
    variable steps
    set b .setup.body
    foreach c [winfo children $b] { pack forget $c }
    # The model list takes the height; the cards of the other steps
    # keep the height of their content.
    if {$step eq "pick"} { pack $b.$step -fill both -expand 1 } else { pack $b.$step -fill x -anchor n }
    audio::stop
    wave::live $b.mic.wave 0
    stepper
    .setup.foot.back configure -state [expr {$step eq "pick" && $mode eq "first" ? "disabled" : "normal"}]
    .setup.foot.back configure -text [expr {$step eq "pick" ? "Cancel" : "Back"}]
    if {$step eq "pick" && $mode eq "first"} { pack forget .setup.foot.back } else { pack .setup.foot.back -side right -padx {0 8} -after .setup.foot.next }
    .setup.foot.note configure -text ""
    switch -- $step {
        pick { cards }
        get { showGet }
        mic { listen }
    }
    nextState
}

proc setup::nextState {} {
    variable current
    variable model
    variable busy
    variable heard
    variable steps
    set last [expr {$current eq [lindex $steps end]}]
    set ok [switch -- $current {
        pick { expr {$model ne ""} }
        get { expr {!$busy && [models::cached $model]} }
        mic { expr {1} }
    }]
    set text [expr {$last ? "Start dictating" : "Continue"}]
    if {$current eq "mic" && $heard < 10} { set text "Skip the check" }
    .setup.foot.next configure -text $text -state [expr {$ok ? "normal" : "disabled"}]
    .setup.foot.back configure -state [expr {$busy ? "disabled" : "normal"}]
}

proc setup::next {} {
    variable current
    variable steps
    variable model
    set i [lsearch $steps $current]
    if {$i == [llength $steps] - 1} {
        audio::stop
        app::finishSetup $model
        return
    }
    go [lindex $steps $i+1]
}

proc setup::back {} {
    variable current
    variable steps
    variable mode
    set i [lsearch $steps $current]
    if {$i == 0} {
        if {$mode eq "add"} { app::showMain }
        return
    }
    go [lindex $steps $i-1]
}

proc setup::setFilter {key} {
    variable filter $key
    cards
}

# The cards of the models that the chips and the search keep.
proc setup::cards {} {
    variable filter
    variable search
    variable model
    set p .setup.body.pick
    foreach key {all downloaded small} {
        ztk::class $p.bar.$key [expr {$key eq $filter ? "add" : "remove"}] on
    }
    set l $p.list
    foreach c [winfo children $l] { destroy $c }
    set found [models::find $filter $search]
    if {![llength $found]} {
        label $l.none -text "No model matches “[string trim $search]”."
        ztk::class $l.none add empty
        pack $l.none -pady 24
        return
    }
    set i 0
    foreach m $found {
        set name [dict get $m name]
        set c [frame $l.c$i]
        ztk::class $c add card model
        if {$name eq $model} { ztk::class $c add selected }
        label $c.title -text [dict get $m title] -anchor w
        ztk::class $c.title add card-title
        label $c.size -text [models::size [dict get $m bytes]] -anchor e
        ztk::class $c.size add card-meta
        label $c.note -text [dict get $m note] -anchor w
        ztk::class $c.note add card-note
        set facts [list]
        if {[dict get $m speed]} { lappend facts "Speed [models::dots [dict get $m speed]]" "Accuracy [models::dots [dict get $m accuracy]]" }
        lappend facts [dict get $m languages] [dict get $m license]
        label $c.facts -text [join $facts "     "] -anchor w
        ztk::class $c.facts add card-meta
        label $c.state -text [expr {[dict get $m cached] ? "✓ Downloaded" : ""}] -anchor e
        ztk::class $c.state add card-state
        grid $c.title $c.size -sticky ew -padx 16 -pady {12 0}
        grid $c.note - -sticky ew -padx 16 -pady {2 0}
        grid $c.facts $c.state -sticky ew -padx 16 -pady {6 12}
        grid columnconfigure $c 0 -weight 1
        foreach part [list $c {*}[winfo children $c]] {
            bind $part <Button-1> [list [namespace current]::choose $name]
            bind $part <Double-Button-1> [list [namespace current]::next]
        }
        pack $c -fill x -pady {0 8}
        incr i
    }
}

proc setup::choose {name} {
    variable model $name
    cards
    nextState
}

proc setup::showGet {} {
    variable model
    set g .setup.body.get
    set m [models::get $model]
    $g.name configure -text [dict get $m title]
    $g.size configure -text "[models::size [dict get $m bytes]] · [dict get $m license] · [dict get $m source]"
    if {[dict get $m cached]} {
        $g.bar configure -value 1000
        status "✓ In the cache of models: [ztcl::speech cache]" done
        pack forget $g.actions.go $g.actions.stop
    } else {
        $g.bar configure -value 0
        status "The model downloads once, into [ztcl::speech cache]. A download that stops goes on from where it was." ""
        $g.actions.go configure -text "Download [models::size [dict get $m bytes]]" -state normal
        pack forget $g.actions.stop
        pack $g.actions.go -side left
    }
}

proc setup::status {text state} {
    set s .setup.body.get.status
    $s configure -text $text
    foreach c {done error} { ztk::class $s [expr {$c eq $state ? "add" : "remove"}] $c }
}

proc setup::download {} {
    variable model
    variable busy 1
    variable cancel 0
    variable got
    variable started [clock milliseconds]
    array unset got
    set g .setup.body.get
    pack forget $g.actions.go
    pack $g.actions.stop -side left
    status "Connecting…" ""
    nextState
    update
    set total [dict get [models::get $model] bytes]
    try {
        ztcl::speech fetch $model -progress [list [namespace current]::progress $total]
    } on ok {} {
        $g.bar configure -value 1000
    } trap {ZTCL SPEECH OFFLINE} {} {
        status "No network. Connect and try again, or copy the model folder from another computer with ztcl::speech import." error
    } on error {msg} {
        if {$cancel} {
            status "Stopped. The next Download goes on from here." ""
        } elseif {[string match *capability* $msg] || [string match *policy* $msg] || [string match *not allowed* $msg]} {
            status "This run of ztk may not download. Start it with --allow audio,mic,socket --net 'allow=huggingface.co:443,*.hf.co:443'." error
        } else {
            status $msg error
        }
    }
    set busy 0
    if {[winfo exists .setup]} {
        if {[models::cached $model]} { showGet }
        if {![models::cached $model]} {
            pack forget $g.actions.stop
            $g.actions.go configure -text "Download"
            pack $g.actions.go -side left
        }
        nextState
    }
}

proc setup::progress {total d} {
    variable cancel
    variable got
    variable started
    if {$cancel || ![winfo exists .setup]} { error "cancelled" }
    set got([dict get $d file]) [dict get $d done]
    set done 0
    foreach f [array names got] { incr done $got($f) }
    set secs [expr {max(0.001, ([clock milliseconds] - $started) / 1000.0)}]
    set rate [expr {$done / $secs}]
    set left [expr {$rate > 0 ? int(($total - $done) / $rate) : 0}]
    .setup.body.get.bar configure -value [expr {min(1000, 1000 * $done / max(1, $total))}]
    set eta [expr {$left >= 60 ? "[expr {$left / 60}] min left" : "$left s left"}]
    status "[models::size $done] of [models::size $total] · [format %.1f [expr {$rate / 1e6}]] MB/s · $eta" ""
    update
}

# The microphone check: the bars, and the state of what comes in.
proc setup::listen {} {
    variable heard 0
    variable blocks 0
    set m .setup.body.mic
    $m.row.input configure -values [audio::inputs]
    if {$::app::conf(device) eq ""} { set ::app::conf(device) default }
    check "Say a few words, as you would to dictate." ""
    if {[catch {audio::start [namespace code heard] $::app::conf(device)} msg]} {
        check "The microphone does not open: $msg. Start ztk with --allow audio,mic." error
        return
    }
    wave::live $m.wave 1
}

proc setup::heard {samples level} {
    variable heard
    variable blocks
    set m .setup.body.mic
    if {![winfo exists $m]} { audio::stop; return }
    wave::push $m.wave $level
    incr blocks
    if {$level > 0.35} { incr heard }
    if {$heard == 10} {
        check "✓ The microphone hears you." done
        nextState
    } elseif {$heard < 10 && $blocks == 150 && $::audio::peak == 0.0} {
        check "The microphone gives only silence. On macOS, turn on the app that runs ztk in System Settings › Privacy & Security › Microphone, then open it again." error
    }
}

proc setup::check {text state} {
    set c .setup.body.mic.check
    $c configure -text $text
    foreach s {done error} { ztk::class $c [expr {$s eq $state ? "add" : "remove"}] $s }
}
