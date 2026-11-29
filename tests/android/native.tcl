# The test app of tests/android-native.sh: the native views of
# ztk::android, the script of tests/ios/native.tcl with the names of
# Android. Android has no SF Symbols: a symbol with no icon of Android
# gives a tab with only its title, and no error.
# It builds a navigation stack with a form, drives the controls with
# invoke, checks each result, and prints one line for each check:
# "ztk-android: ok NAME" or "ztk-android: FAIL NAME: DETAIL". The last line is
# "ztk-android: done N failures". Then it pushes a detail screen and stays,
# so the shell takes a picture.
# SPDX-License-Identifier: BSD-2-Clause

proc say {text} { puts "ztk-android: $text"; flush stdout }
set failures 0
proc check {name script want} {
    if {[catch {uplevel #0 $script} got]} {
        say "FAIL $name: error $got"
        incr ::failures
    } elseif {$got ne $want} {
        say "FAIL $name: got {$got}, want {$want}"
        incr ::failures
    } else {
        say "ok $name"
    }
}
proc checkError {name script pattern} {
    if {![catch {uplevel #0 $script} got]} {
        say "FAIL $name: no error, result {$got}"
        incr ::failures
    } elseif {![string match $pattern $got]} {
        say "FAIL $name: error {$got}, want {$pattern}"
        incr ::failures
    } else {
        say "ok $name"
    }
}

# A form screen: a subclass of ztk::android::Screen, as a script writes one.
oo::class create Settings {
    superclass ztk::android::Screen
    variable name ripe saved
    constructor {} {
        next -title Settings
        set saved 0
        my add label -text "Your name" -font headline
        set name [my add textfield -placeholder "Ada" -command [list [self] done]]
        set row [my add stack -axis horizontal -spacing 12]
        $row add label -text "Ripe fruit only"
        set ripe [$row add switch -on 1 -command [list [self] changed]]
        my add button -text "Save" -command [list [self] save]
    }
    method name {} { return $name }
    method ripe {} { return $ripe }
    method changed {sw} { set ::changed [$sw cget -on] }
    method done {field} { set ::done [$field cget -text] }
    method save {button} {
        incr saved
        set ::saved $saved
    }
}

check namespace {namespace exists ztk::android} 1
set s [Settings new]
set nav [ztk::android::NavigationStack new $s]
ztk::android::app root $nav
check title {$s cget -title} Settings
check views {llength [$s views]} 4
check navigation {$s navigationStack} $nav

# A button: invoke runs -command with the button appended.
set save [lindex [$s views] end]
check button-text {$save cget -text} Save
$save invoke
update
check button-command {set ::saved} 1

# A switch: invoke turns it and runs -command.
set sw [$s ripe]
check switch-start {$sw cget -on} 1
$sw invoke
update
check switch-command {set ::changed} 0
$sw configure -on 1
check switch-configure {$sw cget -on} 1

# A text field: -text is live, Return runs -command.
set field [$s name]
$field configure -text "Grace"
check field-text {$field cget -text} Grace
$field invoke
update
check field-command {set ::done} Grace
check field-placeholder {$field cget -placeholder} Ada

# configure with no value, and the errors.
check configure-one {$save configure -style} {-style filled filled}
checkError bad-option {$save configure -colour red} {unknown option "-colour": must be *}
checkError bad-value {$save configure -enabled maybe} {expected boolean value but got "maybe"}
checkError bad-font {ztk::android::Label new -font huge} {bad font "huge": must be *}
checkError bad-color {ztk::android::Label new -color nosuch} {bad color "nosuch": must be *}
checkError bad-kind {$s add slider} {bad kind "slider": must be *}
checkError not-screen {ztk::android::NavigationStack new $save} {"*" is not a screen}
checkError app-root {ztk::android::app root $save} {"*" is not a screen, a navigation stack, or a tab screen}
checkError no-view {ztk::android::_view get 9999 text} {no native view "9999"}

# destroy frees the view and its handle.
set tmp [ztk::android::Label new -text gone]
set h [$tmp _handle]
$tmp destroy
checkError destroyed [list ztk::android::_view get $h text] "no native view \"$h\""

# An error in -command goes to bgerror, and the app goes on.
proc bgerror {msg} { set ::bg $msg }
set boom [$s add button -text Boom -command {error "boom"}]
$boom invoke
update
check bgerror {set ::bg} boom
$boom destroy
check views-after-destroy {llength [$s views]} 4

# The examples of docs/commands/android/screen.md and others.
oo::class create Counter {
    superclass ztk::android::Screen
    variable count label
    constructor {} {
        next -title Counter
        set count 0
        set label [my add label -text "0 taps" -font largeTitle]
        my add button -text "Add one" -command [list [self] tap]
    }
    method tap {button} {
        incr count
        $label configure -text "$count taps"
    }
    method label {} { return $label }
}
set counter [Counter new]
[lindex [$counter views] 1] invoke
update
check doc-counter {[$counter label] cget -text} "1 taps"
set row [$counter add stack -axis horizontal -spacing 12]
$row add label -text "Wi-Fi"
set wifi [$row add switch -on 1 -command {apply {{sw} {set ::wifi [$sw cget -on]}}}]
$wifi invoke
update
check doc-stack {set ::wifi} 0
check doc-stack-views {llength [$row views]} 2
$counter destroy
check doc-counter-freed {info object isa object $wifi} 0

# A list screen: the data source is a subclass.
oo::class create Fruit {
    superclass ztk::android::ListScreen
    variable asked
    constructor {} {
        set asked {}
        next -title Fruit -style insetGrouped
    }
    method sections {} { return 2 }
    method rows {section} { expr {$section == 0 ? 3 : 2} }
    method title {section} { lindex {Orchard Berries} $section }
    method cell {section row cell} {
        set name [lindex {{Apples Pears Plums} {Cherries Figs}} $section $row]
        lappend asked $name
        $cell configure -text $name -detail "Row $row" -accessory disclosure -indent [expr {$section}] -symbol leaf
    }
    method select {section row} { set ::picked [list $section $row] }
    method actions {section row} { list {Delete destructive} Flag }
    method swiped {section row label} { set ::swiped [list $section $row $label] }
    method asked {} { return $asked }
}
set fruit [Fruit new]
check list-style {$fruit cget -style} insetGrouped
checkError list-style-ro {$fruit configure -style plain} {-style of a list is set by new only}
checkError list-add {$fruit add label} {unknown method "add": *}
$fruit invoke 1 0
check list-select {set ::picked} {1 0}
checkError cell-outside {ztk::android::_view cell [$fruit _handle] text x} {no cell to change: *}
checkError list-bad-style {ztk::android::ListScreen new -style fancy} {bad style "fancy": *}
check swipe-count {ztk::android::_view swipeactions [$fruit _handle] 0 1} 2
$fruit invokeAction 0 1 0
check swipe-delete {set ::swiped} {0 1 Delete}
$fruit invokeAction 1 0 1
check swipe-flag {set ::swiped} {1 0 Flag}
set plainList [ztk::android::ListScreen new]
check swipe-none {ztk::android::_view swipeactions [$plainList _handle] 0 0} 0
$plainList destroy

# The errors of an alert.
checkError alert-option {ztk::android::alert -colour red} {unknown option "-colour": must be *}
checkError alert-style {ztk::android::alert -style popup} {bad style "popup": must be alert or sheet}
checkError alert-nobutton {ztk::android::alert -buttons {}} {an alert needs a button}
checkError alert-button-style {ztk::android::alert -buttons {{Go loud}}} {bad button style "loud": *}
check alert-objects-freed {llength [info class instances ztk::android::Alert]} 0
set closedLog {}

# The example of docs/commands/android/listscreen.md, with select.
oo::class create DocFruit {
    superclass ztk::android::ListScreen
    variable names
    constructor {} {
        set names {{Apples Pears Plums} {Cherries Figs}}
        next -title Fruit
    }
    method sections {} { llength $names }
    method rows {section} { llength [lindex $names $section] }
    method title {section} { lindex {Orchard Berries} $section }
    method cell {section row cell} {
        $cell configure -text [lindex $names $section $row] -symbol leaf -accessory disclosure
    }
    method select {section row} {
        set name [lindex $names $section $row]
        set detail [ztk::android::Screen new -title $name]
        $detail add label -text "$name are in season."
        my push $detail
    }
}
set docFruit [DocFruit new]
set docNav [ztk::android::NavigationStack new $docFruit]
check doc-list-sections {$docFruit sections} 2
$docFruit invoke 1 1
check doc-list-push {llength [$docNav screens]} 2
check doc-list-detail {[lindex [$docNav screens] 1] cget -title} Figs
$docNav destroy
check doc-list-freed {info object isa object $docFruit} 0

# A detail screen on the stack. It leaves the stack with pop: its method
# closed runs, and it is destroyed.
oo::class create Detail {
    superclass ztk::android::Screen
    method closed {} { lappend ::closedLog [self] }
}
set detail [Detail new -title "Plums"]
$detail add label -text "A plum is a stone fruit." -color secondaryLabel
$s push $detail
check screens {llength [$nav screens]} 2
after 1500 {
    $detail pop
    after 1500 {
        check closed {expr {$::closedLog eq [list $detail]}} 1
        check closed-destroyed {info object isa object $detail} 0
        check screens-after-close {llength [$nav screens]} 1
        # A long column scrolls: 30 labels on the root screen.
        for {set i 1} {$i <= 30} {incr i} { $s add label -text "Line $i" }
        $s push $fruit
        after 1500 {
            check list-cells {expr {[llength [$fruit asked]] >= 5}} 1
            check list-first {lindex [$fruit asked] 0} Apples
            # An alert over the list: a tap on Delete runs -command.
            set ::alert [ztk::android::alert -title "Delete Plums?" -message "The fruit leaves the list." \
                -buttons {{Cancel cancel} {Delete destructive}} -command {apply {{label} {set ::alertPicked $label}}}]
            check alert-buttons {$::alert buttons} {Cancel Delete}
            after 1500 {
                $::alert invoke 1
                check alert-picked {set ::alertPicked} Delete
                check alert-destroyed {info object isa object $::alert} 0
                # The example of docs/commands/android/alert.md.
                set doc [ztk::android::alert -title "Delete Plums?" -message "Plums leave the list." \
                    -buttons {{Cancel cancel} {Delete destructive}} \
                    -command {apply {{label} {if {$label eq "Delete"} {set ::docAlert deleted}}}}]
                $doc invoke 1
                check doc-alert {set ::docAlert} deleted
                # A tab screen as the root: a navigation stack and a list.
                set home [ztk::android::Screen new -title Today]
                $home add label -text "Three notes today."
                set homeNav [ztk::android::NavigationStack new $home]
                set tabList [Fruit new]
                set tabs [ztk::android::TabScreen new -command {apply {{t} {set ::tabPicked [$t cget -selected]}}}]
                check tabs-add {$tabs add $homeNav -title Today -symbol calendar} $homeNav
                $tabs add $tabList -title Fruit -symbol leaf
                check tabs-list {llength [$tabs tabs]} 2
                check tabs-symbol {set t2 [ztk::android::TabScreen new]; $t2 add [ztk::android::Screen new] -symbol no.such.symbol; set n [llength [$t2 tabs]]; $t2 destroy; set n} 1
                checkError tabs-child {$tabs add $save} {"*" is not a screen or a navigation stack}
                checkError tabs-option {$tabs add $home -badge 3} {unknown option "-badge": must be -symbol or -title}
                ztk::android::app root $tabs
                check tabs-selected {$tabs cget -selected} 0
                $tabs invoke 1
                check tabs-invoke {list [$tabs cget -selected] $::tabPicked} {1 1}
                checkError tabs-range {$tabs configure -selected 5} {no tab 5: the tab screen has 2 tabs}
                $tabs configure -selected 0
                # The example of docs/commands/android/tabscreen.md.
                set docTabs [ztk::android::TabScreen new]
                $docTabs add [ztk::android::NavigationStack new [ztk::android::Screen new -title Notes]] -title Notes -symbol note.text
                $docTabs add [ztk::android::NavigationStack new [ztk::android::Screen new -title Settings]] -title Settings -symbol gear
                check doc-tabs {llength [$docTabs tabs]} 2
                $docTabs destroy
                # An action sheet, left on the screen for the picture.
                ztk::android::alert -style sheet -title "Plums" -buttons {Share {Delete destructive} {Cancel cancel}}
                after 1500 {
                    say "done $failures failures"
                    say ready
                }
            }
        }
    }
}
