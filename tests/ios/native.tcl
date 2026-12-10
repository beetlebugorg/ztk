# The test app of tests/ios-native.sh: the native views of ztk::ios.
# It builds a navigation stack with a form, drives the controls with
# invoke, checks each result, and prints one line for each check:
# "ztk-ios: ok NAME" or "ztk-ios: FAIL NAME: DETAIL". The last line is
# "ztk-ios: done N failures". Then it pushes a detail screen and stays,
# so the shell takes a picture.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

proc say {text} { puts "ztk-ios: $text"; flush stdout }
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

# A form screen: a subclass of ztk::ios::Screen, as a script writes one.
oo::class create Settings {
    superclass ztk::ios::Screen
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

check namespace {namespace exists ztk::ios} 1
# A Tk screen while the Tk window is the root of the window: UIKit refuses
# a root controller in a navigation stack, so the backend puts an empty
# root first.
set early [ztk::ios::TkScreen new -title Start]
set earlyNav [ztk::ios::NavigationStack new $early]
check tkscreen-from-root {llength [$earlyNav screens]} 1
$earlyNav destroy
check tkscreen-freed {info object isa object $early} 0
set s [Settings new]
set nav [ztk::ios::NavigationStack new $s]
ztk::ios::app root $nav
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

# A text view with a row of buttons over the keyboard.
set note [$s add textview -text "First line" -accessory {Indent Outdent Done} \
    -accessorycommand {apply {{view label} {set ::accessoryLabel $label}}}]
check textview-text {$note cget -text} "First line"
$note configure -text "Two\nlines"
check textview-text2 {$note cget -text} "Two\nlines"
check textview-accessory {$note cget -accessory} {Indent Outdent Done}
$note tapAccessory 2
check textview-tap {set ::accessoryLabel} Done
$note focus
$note blur
$field configure -accessory {Next Done} -accessorycommand {apply {{view label} {set ::fieldLabel $label}}}
$field tapAccessory 0
check textfield-tap {set ::fieldLabel} Next
# The keyboard of a text field (ztk#917): the view reads its kind back.
set year [$s add textfield -placeholder Year -keyboard number]
check keyboard-number {ztk::ios::_view get [$year _handle] keyboard} number
foreach kind {decimal email url text} {
    $year configure -keyboard $kind
    check keyboard-$kind {ztk::ios::_view get [$year _handle] keyboard} $kind
}
$year configure -keyboard number -secure 1
check keyboard-cget {$year cget -keyboard} number
checkError keyboard-bad {$year configure -keyboard phone} {bad keyboard "phone": must be decimal, email, number, text, or url}
$year destroy
# A segmented control and a picker (ztk#916): -selected reads the view,
# and invoke runs -command through the native event.
set seg [$s add segmented -selected 1 -items {Raw Graded Sealed} -command {apply {{c} {set ::segPicked [$c cget -selected]}}}]
check segmented-selected {$seg cget -selected} 1
$seg invoke 2
update
check segmented-command {set ::segPicked} 2
$seg configure -items {Raw Graded}
check segmented-keep {$seg cget -selected} 0
$seg configure -selected -1
check segmented-none {$seg cget -selected} -1
checkError segmented-bad {$seg configure -selected 5} {bad selected "5": must be -1 or an index from 0 to 1}
set grade [$s add picker -items {10 9.5 9 8.5} -selected 2 -command {apply {{p} {set ::gradePicked [$p cget -selected]}}}]
check picker-selected {$grade cget -selected} 2
$grade invoke 3
update
check picker-command {set ::gradePicked} 3
$grade configure -items {10 9.5}
check picker-keep {$grade cget -selected} 0
checkError picker-bad {$grade configure -selected -1} {bad selected "-1": must be an index from 0 to 1}
checkError picker-empty {[ztk::ios::Picker new] configure -selected 3} {bad selected "3": the list of items is empty}
$seg destroy
$grade destroy
# A slider (ztk#1911): the range goes first, the value is clamped, and
# invoke runs -command with the value.
set swing [$s add slider -value 0.6 -from 0.5 -to 0.75 -command {apply {{v} {set ::swung $v}}}]
check slider-value {format %.2f [$swing cget -value]} 0.60
$swing invoke 2
update
check slider-clamp {format %.2f $::swung} 0.75
checkError slider-bad {$swing configure -to loud} {expected floating-point number but got "loud"}
$swing destroy
# Rows in and out of a list with the animation of the system (ztk#915).
# The list is on the screen, so the rows animate; `_view get H rows`
# gives the count of each section that the view shows.
oo::class create Plants {
    superclass ztk::ios::ListScreen
    variable items
    constructor {} {
        set items {Basil Mint Sage}
        next -title Plants
    }
    method rows {section} { llength $items }
    method cell {section row cell} { $cell configure -text [lindex $items $row] }
    method plant {row name} {
        set items [linsert $items $row $name]
        my insertRows 0 [list $row]
    }
    method unplant {rows} {
        foreach row [lsort -integer -decreasing $rows] { set items [lreplace $items $row $row] }
        my deleteRows 0 $rows
    }
    method items {} { return $items }
}
proc settle {ms} {
    after $ms {set ::settled 1}
    vwait ::settled
}
set plants [Plants new]
$s push $plants
settle 1200
check rows-start {ztk::ios::_view get [$plants _handle] rows} 3
$plants plant 1 Rosemary
settle 800
check rows-insert {ztk::ios::_view get [$plants _handle] rows} 4
$plants unplant {0 2}
settle 800
check rows-delete {ztk::ios::_view get [$plants _handle] rows} 2
check rows-items {$plants items} {Rosemary Sage}
# An insert with no change of the data: the counts do not fit, and the
# list loads again with no animation. UIKit would throw.
check rows-mismatch {$plants insertRows 0 0} {}
settle 500
check rows-mismatch-count {ztk::ios::_view get [$plants _handle] rows} 2
checkError rows-bad-row {$plants insertRows 0 x} {bad row "x": must be 0 or more}
checkError rows-twice {$plants deleteRows 0 {1 1}} {row "1" is twice in the list}
$plants pop
settle 1200
$field configure -accessory {}
# The example of docs/commands/ios/textview.md.
set docView [$s add textview -text "A note" -accessory {Indent Done} \
    -accessorycommand {apply {{view label} {if {$label eq "Done"} {$view blur}; set ::docLabel $label}}}]
$docView focus
$docView tapAccessory 1
check doc-textview {set ::docLabel} Done
$docView destroy
# A date picker.
set picker [$s add datepicker -date 1798761600 -command {apply {{p} {set ::pickedDate [$p cget -date]}}}]
check datepicker-date {$picker cget -date} 1798761600
$picker invoke
update
check datepicker-command {set ::pickedDate} 1798761600
$picker configure -mode time -style wheels
check datepicker-mode {$picker cget -mode} time
checkError datepicker-bad-mode {$picker configure -mode week} {bad mode "week": must be date, dateAndTime, or time}
checkError datepicker-bad-style {$picker configure -style dial} {bad style "dial": must be *}
checkError datepicker-bad-date {$picker configure -date soon} {expected a number of seconds but got "soon"}
$picker destroy
# The example of docs/commands/ios/datepicker.md.
set docScreen [ztk::ios::Screen new -title Reminder]
$docScreen add label -text "Water the plants on"
set docPicker [$docScreen add datepicker -style inline -command {apply {{p} {set ::docDate [clock format [$p cget -date] -format "%e %B %Y"]}}}]
$docPicker invoke
update
check doc-datepicker {regexp {^ ?\d+ [A-Z][a-z]+ \d{4}$} $::docDate} 1
$docScreen destroy
# An image view (ztk#919): a photo of 200 by 100 pixels at density 2 is
# an image of 100 by 50 points. With -height 0 the view has the shape of
# the photo at the width of the column; with -height it has that height.
set photo [image create photo -width 200 -height 100]
$photo put {{#3a7bd5 #00d2ff}} -to 0 0 200 100
$photo configure -density 2
set pic [$s add image -image $photo -accessibilityLabel "A blue band"]
check image-size {ztk::ios::_view get [$pic _handle] image} {100 50}
after 300 {set ::laidOut 1}
vwait ::laidOut
check image-shape {lassign [ztk::ios::_view get [$pic _handle] size] w h; expr {$w > 100 && abs($h - $w / 2.0) < 1}} 1
$pic configure -height 80 -fit fill
after 300 {set ::laidOut 2}
vwait ::laidOut
check image-height {lindex [ztk::ios::_view get [$pic _handle] size] 1} 80
checkError image-bad-fit {$pic configure -fit tile} {bad fit "tile": must be fill, fit, or stretch}
checkError image-bad-height {$pic configure -height tall} {bad height "tall": must be *}
checkError image-no-photo {$pic configure -image nosuch} {image "nosuch" doesn't exist}
$pic configure -image {}
check image-none {ztk::ios::_view get [$pic _handle] image} {}
$pic destroy
checkError focus-label {ztk::ios::_view focus [[ztk::ios::Label new] _handle]} {"*" is not a text field or a text view}
checkError textview-font {$note configure -font huge} {bad font "huge": *}
checkError textview-option {$note configure -placeholder x} {unknown option "-placeholder": must be *}

# configure with no value, and the errors.
check configure-one {$save configure -style} {-style filled filled}
checkError bad-option {$save configure -colour red} {unknown option "-colour": must be *}
checkError bad-value {$save configure -enabled maybe} {expected boolean value but got "maybe"}
checkError bad-font {ztk::ios::Label new -font huge} {bad font "huge": must be *}
checkError bad-color {ztk::ios::Label new -color nosuch} {bad color "nosuch": must be *}
checkError bad-kind {$s add knob} {bad kind "knob": must be *}
checkError not-screen {ztk::ios::NavigationStack new $save} {"*" is not a screen}
checkError app-root {ztk::ios::app root $save} {"*" is not a screen, a navigation stack, or a tab screen}
checkError no-view {ztk::ios::_view get 9999 text} {no native view "9999"}

# destroy frees the view and its handle.
set tmp [ztk::ios::Label new -text gone]
set h [$tmp _handle]
$tmp destroy
checkError destroyed [list ztk::ios::_view get $h text] "no native view \"$h\""

# An error in -command, and the app goes on.
set boom [$s add button -text Boom -command {error "boom"}]
# invoke runs -command at once, as the invoke of a Tk button does, so its
# error comes out of invoke; a tap gives it to bgerror.
checkError invoke-error {$boom invoke} boom
$boom destroy
check views-after-destroy {llength [$s views]} 5

# The examples of docs/commands/ios/screen.md and others.
oo::class create Counter {
    superclass ztk::ios::Screen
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
    superclass ztk::ios::ListScreen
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
checkError cell-outside {ztk::ios::_view cell [$fruit _handle] text x} {no cell to change: *}
checkError list-bad-style {ztk::ios::ListScreen new -style fancy} {bad style "fancy": *}
check swipe-count {ztk::ios::_view swipeactions [$fruit _handle] 0 1} 2
$fruit invokeAction 0 1 0
check swipe-delete {set ::swiped} {0 1 Delete}
$fruit invokeAction 1 0 1
check swipe-flag {set ::swiped} {1 0 Flag}
set plainList [ztk::ios::ListScreen new]
check swipe-none {ztk::ios::_view swipeactions [$plainList _handle] 0 0} 0
$plainList destroy

# tk appdata is the root folder of the file commands of the app, and a
# script writes a file there.
check appdata {tk appdata} /
set f [open [file join [tk appdata] appdata-test.txt] w]
puts -nonewline $f saved
close $f
check appdata-file {set f [open [file join [tk appdata] appdata-test.txt]]; set t [read $f]; close $f; set t} saved
file delete [file join [tk appdata] appdata-test.txt]

# The errors of an alert.
checkError alert-option {ztk::ios::alert -colour red} {unknown option "-colour": must be *}
checkError alert-style {ztk::ios::alert -style popup} {bad style "popup": must be alert or sheet}
checkError alert-nobutton {ztk::ios::alert -buttons {}} {an alert needs a button}
checkError alert-button-style {ztk::ios::alert -buttons {{Go loud}}} {bad button style "loud": *}
check alert-objects-freed {llength [info class instances ztk::ios::Alert]} 0

# The errors of the photo picker.
checkError photos-option {ztk::ios::photos -count 2} {unknown option "-count": must be -command, -filter, -format, or -limit}
checkError photos-format {ztk::ios::photos -format heic} {bad format "heic": must be original or png}
checkError photos-filter {ztk::ios::photos -filter music} {bad filter "music": must be any, images, or videos}
checkError photos-limit {ztk::ios::photos -limit -1} {expected a count but got "-1"}
check photos-objects-freed {llength [info class instances ztk::ios::PhotoPicker]} 0
# A file of the root folder for the picks of the tests: a PNG of 1 by 1.
set f [open /photo-test.png wb]
puts -nonewline $f [binary decode base64 iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==]
close $f
# A JPEG of 16 by 8 with the EXIF orientation 6: the photo turns by a
# quarter, so its PNG is 8 by 16.
set f [open /photo-turn.jpg wb]
puts -nonewline $f [binary decode base64 /9j/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAAD/4AAQSkZJRgABAQAASABIAAD/4QBMRXhpZgAATU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAA6ABAAMAAAABAAEAAKACAAQAAAABAAAAEKADAAQAAAABAAAACAAAAAD/7QA4UGhvdG9zaG9wIDMuMAA4QklNBAQAAAAAAAA4QklNBCUAAAAAABDUHYzZjwCyBOmACZjs+EJ+/8AAEQgACAAQAwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAAAAAAABAgMEBQYHCAkKC//EALUQAAIBAwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX29/j5+v/EAB8BAAMBAQEBAQEBAQEAAAAAAAABAgMEBQYHCAkKC//EALURAAIBAgQEAwQHBQQEAAECdwABAgMRBAUhMQYSQVEHYXETIjKBCBRCkaGxwQkjM1LwFWJy0QoWJDThJfEXGBkaJicoKSo1Njc4OTpDREVGR0hJSlNUVVZXWFlaY2RlZmdoaWpzdHV2d3h5eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uLj5OXm5+jp6vLz9PX29/j5+v/bAEMAAgICAgICAwICAwQDAwMEBQQEBAQFBwUFBQUFBwgHBwcHBwcICAgICAgICAoKCgoKCgsLCwsLDQ0NDQ0NDQ0NDf/bAEMBAgICAwMDBgMDBg0JBwkNDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDf/dAAQAAf/aAAwDAQACEQMRAD8A+L6+Q6+vK+Q6/qj9mX/zUn/cp/7sn9qftDP+ZB/3Nf8Auuf/2Q==]
close $f
set closedLog {}

# Search and reorder: a list of five names.
oo::class create Names {
    superclass ztk::ios::ListScreen
    variable all shown
    constructor {} {
        set all {Ada Alan Grace Linus Barbara}
        set shown $all
        next -title Names -search 1
    }
    method rows {section} { llength $shown }
    method cell {section row cell} { $cell configure -text [lindex $shown $row] }
    method search {text} {
        set shown [lsearch -all -inline -nocase -glob $all *$text*]
        my reload
    }
    method movable {section row} { return 1 }
    method move {fs fr ts tr} {
        set item [lindex $all $fr]
        set all [linsert [lreplace $all $fr $fr] $tr $item]
        set shown $all
    }
    method shown {} { return $shown }
}
set names [Names new]
check search-on {$names cget -search} 1
$names invokeSearch al
check search-filter {$names shown} {Alan}
check search-text {$names searchText} al
$names invokeSearch ""
check search-clear {llength [$names shown]} 5
$names configure -editing 1
check editing-on {$names cget -editing} 1
check movable {ztk::ios::_query [$names _handle] movable 0 2} 1
$names invokeMove 0 2 0 0
check move {$names shown} {Grace Ada Alan Linus Barbara}
$names configure -editing 0 -search 0
check editing-off {$names cget -editing} 0
$names destroy
# The search and the reorder of docs/platforms/ios/features.md.
oo::class create DocNames {
    superclass ztk::ios::ListScreen
    variable all shown
    constructor {} {
        set all {Ada Alan Grace Linus}
        set shown $all
        next -title Names -search 1 -editing 1
    }
    method rows {section} { llength $shown }
    method cell {section row cell} { $cell configure -text [lindex $shown $row] }
    method search {text} {
        set shown [lsearch -all -inline -nocase -glob $all *$text*]
        my reload
    }
    method movable {section row} { expr {[llength $shown] == [llength $all]} }
    method move {fromSection fromRow toSection toRow} {
        set name [lindex $all $fromRow]
        set all [linsert [lreplace $all $fromRow $fromRow] $toRow $name]
        set shown $all
    }
    method shown {} { return $shown }
}
set docNames [DocNames new]
$docNames invokeMove 0 3 0 1
check doc-names-move {$docNames shown} {Ada Linus Alan Grace}
$docNames invokeSearch gr
check doc-names-search {$docNames shown} {Grace}
check doc-names-movable {ztk::ios::_query [$docNames _handle] movable 0 0} 0
$docNames destroy

# The example of docs/commands/ios/listscreen.md, with select.
oo::class create DocFruit {
    superclass ztk::ios::ListScreen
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
        set detail [ztk::ios::Screen new -title $name]
        $detail add label -text "$name are in season."
        my push $detail
    }
}
set docFruit [DocFruit new]
set docNav [ztk::ios::NavigationStack new $docFruit]
check doc-list-sections {$docFruit sections} 2
$docFruit invoke 1 1
check doc-list-push {llength [$docNav screens]} 2
check doc-list-detail {[lindex [$docNav screens] 1] cget -title} Figs
$docNav destroy
check doc-list-freed {info object isa object $docFruit} 0

# A detail screen on the stack. It leaves the stack with pop: its method
# closed runs, and it is destroyed.
oo::class create Detail {
    superclass ztk::ios::Screen
    method closed {} { lappend ::closedLog [self] }
}
set detail [Detail new -title "Plums"]
$detail add label -text "A plum is a stone fruit." -color secondaryLabel
$detail add image -image $photo -height 120 -fit fill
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
            set ::alert [ztk::ios::alert -title "Delete Plums?" -message "The fruit leaves the list." \
                -buttons {{Cancel cancel} {Delete destructive}} -command {apply {{label} {set ::alertPicked $label}}}]
            check alert-buttons {$::alert buttons} {Cancel Delete}
            # Two picks of the photo picker: two files, and Cancel. The
            # files load on threads of the system, so the checks wait.
            set ::photosPicked none
            set ::photosCancel none
            set ::picker [ztk::ios::photos -limit 2 -command {apply {{files} {set ::photosPicked $files}}}]
            $::picker invoke /photo-test.png /photo-test.png
            set ::photosTurn none
            [ztk::ios::photos -command {apply {{files} {set ::photosTurn $files}}}] invoke /photo-turn.jpg
            set ::photosOriginal none
            set original [ztk::ios::photos -format original -command {apply {{files} {set ::photosOriginal $files}}}]
            $original invoke /photo-test.png
            set cancel [ztk::ios::photos -filter any -command {apply {{files} {set ::photosCancel $files}}}]
            $cancel invoke
            # A file out of the root folder, and a file that is not there.
            # The example of docs/commands/ios/photos.md.
            set docPhotos [ztk::ios::photos -limit 4 -command {apply {{files} {
                foreach f $files { puts "[file tail $f]: [file size $f] bytes" }
            }}}]
            check doc-photos {$docPhotos invoke /photo-test.png} {}
            checkError photos-escape {[ztk::ios::photos] invoke /../../../no-such-photo.png} {couldn't access "/../../../no-such-photo.png": permission denied}
            checkError photos-missing {[ztk::ios::photos] invoke /no-such-photo.png} {no file "/no-such-photo.png"}
            after 1500 {
                check photos-count {llength $::photosPicked} 2
                check photos-folder {string match /ztk-photos/*.png [lindex $::photosPicked 0]} 1
                check photos-distinct {expr {[lindex $::photosPicked 0] ne [lindex $::photosPicked 1]}} 1
                # The format png writes the picture again; original copies the file.
                check photos-original {file size [lindex $::photosOriginal 0]} 70
                check photos-image {image width [image create photo -file [lindex $::photosPicked 1]]} 1
                set turned [image create photo -file [lindex $::photosTurn 0]]
                check photos-turn {list [image width $turned] [image height $turned]} {8 16}
                check photos-destroyed {info object isa object $::picker} 0
                check photos-cancel {set ::photosCancel} {}
                foreach p [info class instances ztk::ios::PhotoPicker] { $p destroy }
                check photos-all-freed {llength [info class instances ztk::ios::PhotoPicker]} 0
                $::alert invoke 1
                check alert-picked {set ::alertPicked} Delete
                check alert-destroyed {info object isa object $::alert} 0
                # The example of docs/commands/ios/alert.md.
                set doc [ztk::ios::alert -title "Delete Plums?" -message "Plums leave the list." \
                    -buttons {{Cancel cancel} {Delete destructive}} \
                    -command {apply {{label} {if {$label eq "Delete"} {set ::docAlert deleted}}}}]
                $doc invoke 1
                check doc-alert {set ::docAlert} deleted
                # A tab screen as the root: a navigation stack and a list.
                set home [ztk::ios::Screen new -title Today]
                $home add label -text "Three notes today."
                set homeNav [ztk::ios::NavigationStack new $home]
                set tabList [Fruit new]
                set tabs [ztk::ios::TabScreen new -command {apply {{t} {set ::tabPicked [$t cget -selected]}}}]
                check tabs-add {$tabs add $homeNav -title Today -symbol calendar} $homeNav
                $tabs add $tabList -title Fruit -symbol leaf
                check tabs-list {llength [$tabs tabs]} 2
                checkError tabs-symbol {$tabs add [ztk::ios::Screen new] -symbol no.such.symbol} {no symbol "no.such.symbol" of the system}
                checkError tabs-child {$tabs add $save} {"*" is not a screen or a navigation stack}
                checkError tabs-option {$tabs add $home -badge 3} {unknown option "-badge": must be -symbol or -title}
                ztk::ios::app root $tabs
                check tabs-selected {$tabs cget -selected} 0
                $tabs invoke 1
                check tabs-invoke {list [$tabs cget -selected] $::tabPicked} {1 1}
                checkError tabs-range {$tabs configure -selected 5} {no tab 5: the tab screen has 2 tabs}
                $tabs configure -selected 0
                # The example of docs/commands/ios/tabscreen.md.
                set docTabs [ztk::ios::TabScreen new]
                $docTabs add [ztk::ios::NavigationStack new [ztk::ios::Screen new -title Notes]] -title Notes -symbol note.text
                $docTabs add [ztk::ios::NavigationStack new [ztk::ios::Screen new -title Settings]] -title Settings -symbol gear
                check doc-tabs {llength [$docTabs tabs]} 2
                $docTabs destroy
                # The Tk window in a navigation stack: the bar of the stack is
                # in the insets of the window.
                after 1000 {
                    set ::topAlone [dict get [tk insets .] top]
                    set ::tkScreen [ztk::ios::TkScreen new -title "Tk window"]
                    set ::tkNav [ztk::ios::NavigationStack new $::tkScreen]
                    ztk::ios::app root $::tkNav
                    checkError tkscreen-two {ztk::ios::TkScreen new} {the Tk window is in a Tk screen already}
                    check tkscreen-title {$::tkScreen cget -title} "Tk window"
                    after 1500 {
                        set top [dict get [tk insets .] top]
                        check tkscreen-insets {expr {$top > $::topAlone + 40}} 1
                        # A native screen over the Tk window, and back.
                        set over [ztk::ios::Screen new -title Native]
                        $over add label -text "Over the Tk window."
                        $::tkScreen push $over
                        after 1200 {
                            check tkscreen-push {llength [$::tkNav screens]} 2
                            $::tkScreen configure -title "Tk"
                            after 1200 {
                                say "done $failures failures"
                                say ready
                            }
                        }
                    }
                }
            }
        }
    }
}
