# The test app of tests/android-native.sh: the native views of
# ztk::android, the script of tests/ios/native.tcl with the names of
# Android.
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
checkError app-root {ztk::android::app root $save} {"*" is not a screen or a navigation stack}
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

# The examples of docs/commands/android.md.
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

# A detail screen on the stack.
set detail [ztk::android::Screen new -title "Plums"]
$detail add label -text "A plum is a stone fruit. The fruit of this list is ripe in late summer." -color secondaryLabel
$detail add button -text "Back" -style tinted -command [list $detail pop]
$s push $detail
check screens {llength [$nav screens]} 2

say "done $failures failures"
say ready
