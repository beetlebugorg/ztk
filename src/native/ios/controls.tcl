# ztk::ios: the controls, objects with options as Tk widgets.
# SPDX-License-Identifier: BSD-2-Clause
#
# A label, an image, a button, a switch, a text field, and a text view: each one is a
# ztk::ios::Object with the options of its view. The first list of each
# constructor has the options and their defaults, and the second list has
# the options that cget reads from UIKit.

# The options of each view.
namespace eval ztk::ios {
    variable viewOptions {-hidden 0 -accessibilityLabel {} -accessibilityHint {}}
}

oo::class create ztk::ios::Label {
    superclass ztk::ios::Object
    constructor {args} {
        next label [dict merge $::ztk::ios::viewOptions {-text {} -font body -color label -lines 0 -align natural}] {-text} {*}$args
    }
}

# An image view: a photo of image create photo, which the view copies
# when -image is set, so a later change of the photo shows after the
# next configure -image. -fit is fit (all of the photo, with bars), fill
# (the view full, the photo cut), or stretch. -height is the height in
# points; 0 gives the view the shape of the photo at the width of the
# column.
oo::class create ztk::ios::Image {
    superclass ztk::ios::Object
    constructor {args} {
        next image [dict merge $::ztk::ios::viewOptions {-image {} -fit fit -height 0}] {} {*}$args
    }
}

oo::class create ztk::ios::Button {
    superclass ztk::ios::Object
    constructor {args} {
        next button [dict merge $::ztk::ios::viewOptions {-text {} -style filled -enabled 1 -command {}}] {-text} {*}$args
    }
}

oo::class create ztk::ios::Switch {
    superclass ztk::ios::Object
    constructor {args} {
        next switch [dict merge $::ztk::ios::viewOptions {-on 0 -enabled 1 -command {}}] {-on} {*}$args
    }
}

# The choice of one item of -items: a segmented control, and a picker
# (a pop-up button with a menu of the items). -selected is the index of
# the selected item; a choice by the user changes it and runs -command.
# -items goes first, so -selected can name an item of the new list.
proc ztk::ios::_itemsFirst {argv} {
    set i [lsearch -exact $argv -items]
    if {$i < 0 || $i % 2} { return $argv }
    return [list {*}[lrange $argv $i $i+1] {*}[lreplace $argv $i $i+1]]
}
oo::class create ztk::ios::Segmented {
    superclass ztk::ios::Object
    constructor {args} {
        next segmented [dict merge $::ztk::ios::viewOptions {-items {} -selected 0 -enabled 1 -command {}}] {-selected} {*}[ztk::ios::_itemsFirst $args]
    }
    # invoke INDEX: selects the item INDEX and runs -command, as a tap does.
    method invoke {index} {
        my configure -selected $index
        next
    }
}
oo::class create ztk::ios::Picker {
    superclass ztk::ios::Object
    constructor {args} {
        next picker [dict merge $::ztk::ios::viewOptions {-items {} -selected 0 -enabled 1 -command {}}] {-selected} {*}[ztk::ios::_itemsFirst $args]
    }
    # invoke INDEX: selects the item INDEX and runs -command, as a choice
    # in the menu does.
    method invoke {index} {
        my configure -selected $index
        next
    }
}

# A date picker: a date, a time, or both, as a compact field that opens a
# calendar, a calendar in the page, or wheels. -date is a number of
# seconds since 1970, as clock seconds gives; a new picker shows the
# current date. A change by the user runs -command.
oo::class create ztk::ios::DatePicker {
    superclass ztk::ios::Object
    constructor {args} {
        next datepicker [dict merge $::ztk::ios::viewOptions {-date {} -mode date -style compact -enabled 1 -command {}}] {-date} {*}$args
    }
}

# The options and the methods of a text field and a text view: the row of
# buttons over the keyboard, and the keyboard focus.
namespace eval ztk::ios {
    variable textOptions {-accessory {} -accessorycommand {}}
}
oo::class create ztk::ios::TextInput {
    # focus: gives the keyboard focus to the view, and the keyboard opens.
    method focus {} {
        ztk::ios::_view focus [my _handle]
        return
    }
    # blur: takes the keyboard focus from the view, and the keyboard closes.
    method blur {} {
        ztk::ios::_view blur [my _handle]
        return
    }
    # tapAccessory INDEX: runs -accessorycommand, as a tap on the button
    # INDEX of the row over the keyboard does (for tests).
    method tapAccessory {index} {
        my _query accessory $index
        return
    }
}

oo::class create ztk::ios::TextField {
    superclass ztk::ios::Object
    mixin ztk::ios::TextInput
    constructor {args} {
        next textfield [dict merge $::ztk::ios::viewOptions $::ztk::ios::textOptions {-text {} -placeholder {} -secure 0 -keyboard text -enabled 1 -command {} -changecommand {}}] {-text} {*}$args
    }
}

# A text view: text of many lines. It grows with its text, and the column
# of its screen scrolls. A change of the text by the user runs
# -changecommand.
oo::class create ztk::ios::TextView {
    superclass ztk::ios::Object
    mixin ztk::ios::TextInput
    constructor {args} {
        next textview [dict merge $::ztk::ios::viewOptions $::ztk::ios::textOptions {-text {} -font body -editable 1 -changecommand {}}] {-text} {*}$args
    }
}
