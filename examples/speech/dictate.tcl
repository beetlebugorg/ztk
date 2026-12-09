# SPDX-License-Identifier: BSD-2-Clause
#! The main screen: dictation into a text area.
#!
#! The Dictate button (or Cmd-D on macOS, Ctrl+D elsewhere) opens the
#! microphone and a stream of the model (`MODEL stream`). Each block of
#! audio goes to the stream and to the bars of wave.tcl. The stream gives
#! partial text, which can still change and shows in the muted color at
#! the end of the text, and final text, which takes its place in the
#! color of the text. Stop (the same button or key, or Escape) ends the
#! utterance: `flush` gives the last final text at once.
#!
#! The head has the model menu (the models of the cache, and Download
#! another model, which opens the setup at the model step) and the
#! language. The foot has the count of words, Copy, and Clear.

namespace eval dictate {
    variable state idle      ;# idle, loading, listening, finishing
    variable stream ""
    variable codes {}        ;# the name of each language to its code
}

proc dictate::build {w} {
    frame $w
    ztk::class $w add page

    frame $w.head
    label $w.head.title -text "Dictation"
    ztk::class $w.head.title add title
    menubutton $w.head.model -menu $w.head.model.m -indicatoron 1
    ztk::class $w.head.model add pill
    menu $w.head.model.m -tearoff 0
    ttk::combobox $w.head.lang -state readonly -width 14
    bind $w.head.lang <<ComboboxSelected>> [namespace code pickLanguage]
    pack $w.head.title -side left
    pack $w.head.lang -side right
    pack $w.head.model -side right -padx {0 8}

    frame $w.live
    ztk::class $w.live add card
    wave::create $w.live.wave
    frame $w.live.row
    button $w.live.row.go -text "Dictate" -command [namespace code toggle]
    ztk::class $w.live.row.go add dictate
    label $w.live.row.status -anchor w
    ztk::class $w.live.row.status add status
    label $w.live.row.key -text "[app::accel D] to start and stop" -anchor e
    ztk::class $w.live.row.key add note
    pack $w.live.row.go -side left
    pack $w.live.row.status -side left -padx 14 -fill x -expand 1
    pack $w.live.row.key -side right
    grid $w.live.wave -sticky ew -padx 16 -pady {16 8}
    grid $w.live.row -sticky ew -padx 16 -pady {0 16}
    grid columnconfigure $w.live 0 -weight 1

    frame $w.doc
    ztk::class $w.doc add card
    text $w.doc.text -wrap word -height 8 -borderwidth 0 -highlightthickness 0 -undo 1 -font TkDefaultFont
    ztk::class $w.doc.text add doc
    label $w.doc.empty -text "Your words appear here as you speak."
    ztk::class $w.doc.empty add empty
    grid $w.doc.text -sticky nsew -padx 6 -pady 6
    grid columnconfigure $w.doc 0 -weight 1
    grid rowconfigure $w.doc 0 -weight 1
    place $w.doc.empty -relx 0.5 -rely 0.5 -anchor center
    bind $w.doc.text <<Modified>> [namespace code changed]

    frame $w.foot
    label $w.foot.count -anchor w
    ztk::class $w.foot.count add note
    button $w.foot.copy -text "Copy" -command [namespace code copy]
    button $w.foot.clear -text "Clear" -command [namespace code clear]
    pack $w.foot.count -side left
    pack $w.foot.copy -side right
    pack $w.foot.clear -side right -padx {0 8}

    grid $w.head -sticky ew -padx 32 -pady {28 16}
    grid $w.live -sticky ew -padx 32
    grid $w.doc -sticky nsew -padx 32 -pady {16 0}
    grid $w.foot -sticky ew -padx 32 -pady {12 24}
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 2 -weight 1

    tagColors
    bind . <<SchemeChanged>> +[namespace code tagColors]
    return $w
}

# The final text in the color of the text, the partial text muted.
proc dictate::tagColors {} {
    set t .main.doc.text
    if {![winfo exists $t]} return
    set dark [expr {[ztk::style scheme] eq "dark"}]
    $t tag configure partial -foreground [expr {$dark ? "#9c9d99" : "#585b61"}]
    $t tag configure fresh -foreground [expr {$dark ? "#f2a36c" : "#a3360e"}]
}

# Fills the model menu and the languages, after a load.
proc dictate::refresh {} {
    variable codes
    set w .main.head
    $w.model configure -text "Model: [models::title $::app::conf(model)]"
    $w.model.m delete 0 end
    foreach name [models::downloaded] {
        $w.model.m add radiobutton -label [models::title $name] -value $name \
            -variable ::app::conf(model) -command [list [namespace current]::switchModel $name]
    }
    $w.model.m add separator
    $w.model.m add command -label "Download another model…" -command {app::showSetup add}
    set codes [dict create [models::langName auto] auto]
    set names {}
    if {$::app::model ne ""} {
        foreach code [dict get [$::app::model info] languages] {
            dict set codes [models::langName $code] $code
            lappend names [models::langName $code]
        }
    }
    $w.lang configure -values [list [models::langName auto] {*}[lsort -dictionary -unique $names]]
    $w.lang set [models::langName $::app::conf(language)]
    setState idle
    changed
}

proc dictate::pickLanguage {} {
    variable codes
    set ::app::conf(language) [dict get $codes [.main.head.lang get]]
    app::saveConf
}

proc dictate::switchModel {name} {
    stop
    setState loading
    update idletasks
    app::loadModel $name
    refresh
}

proc dictate::setState {s} {
    variable state $s
    set r .main.live.row
    set text [dict get {
        idle "Ready"
        loading "Loading the model…"
        listening "Listening…"
        finishing "Finishing…"
    } $s]
    if {$s eq "idle" && $::app::model eq ""} { set text "No model is loaded" }
    $r.status configure -text $text
    $r.go configure -text [expr {$s eq "listening" ? "Stop" : "Dictate"}] \
        -state [expr {$s in {idle listening} && $::app::model ne "" ? "normal" : "disabled"}]
    ztk::class $r.go [expr {$s eq "listening" ? "add" : "remove"}] live
    wave::live .main.live.wave [expr {$s eq "listening"}]
}

proc dictate::toggle {} {
    variable state
    switch -- $state {
        idle { start }
        listening { stop }
    }
}

proc dictate::start {} {
    variable stream
    if {$::app::model eq ""} return
    set stream [uplevel #0 [list $::app::model stream -rate 16000 -language $::app::conf(language) \
        -partial [namespace code partial] -final [namespace code final]]]
    if {[catch {audio::start [namespace code block] $::app::conf(device)} msg]} {
        $stream close
        set stream ""
        .main.live.row.status configure -text "The microphone does not open: $msg"
        return
    }
    setState listening
}

proc dictate::block {samples level} {
    variable stream
    if {$stream eq ""} return
    $stream feed $samples
    wave::push .main.live.wave $level
}

proc dictate::stop {} {
    variable stream
    variable state
    if {$state ne "listening"} return
    audio::stop
    setState finishing
    update idletasks
    if {$stream ne ""} {
        $stream flush
        $stream close
        set stream ""
    }
    setState idle
}

# The partial text replaces the last partial text at the end.
proc dictate::partial {d} {
    set t .main.doc.text
    $t delete {*}[or [$t tag ranges partial] {end end}]
    set text [string trim [dict get $d text]]
    if {$text eq ""} return
    $t insert end-1c [sep $t]$text partial
    $t see end
}

proc dictate::final {d} {
    set t .main.doc.text
    $t delete {*}[or [$t tag ranges partial] {end end}]
    set text [string trim [dict get $d text]]
    if {$text eq ""} return
    $t tag remove fresh 1.0 end
    $t insert end-1c [sep $t]$text fresh
    $t see end
    # The new words take the accent for a moment, then the color of the text.
    after 900 [list $t tag remove fresh 1.0 end]
}

proc dictate::or {list default} { expr {[llength $list] ? $list : $default} }

# A space before new text, unless the text is empty or ends in a space.
proc dictate::sep {t} {
    set last [$t get end-2c end-1c]
    expr {$last eq "" || [string is space $last] ? "" : " "}
}

proc dictate::content {} { string trim [.main.doc.text get 1.0 end-1c] }

proc dictate::changed {} {
    set t .main.doc.text
    # The reset of the flag gives <<Modified>> again: reset only a set flag.
    if {[$t edit modified]} { $t edit modified 0 }
    set n [llength [regexp -all -inline {\S+} [content]]]
    .main.foot.count configure -text [expr {$n == 1 ? "1 word" : "$n words"}]
    if {$n} { place forget .main.doc.empty } else { place .main.doc.empty -relx 0.5 -rely 0.5 -anchor center }
    set s [expr {$n ? "normal" : "disabled"}]
    .main.foot.copy configure -state $s
    .main.foot.clear configure -state $s
}

proc dictate::copy {} {
    clipboard clear
    clipboard append [content]
    .main.foot.copy configure -text "✓ Copied"
    after 1500 {catch {.main.foot.copy configure -text "Copy"}}
}

proc dictate::clear {} {
    .main.doc.text delete 1.0 end
    changed
}
