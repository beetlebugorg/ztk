# ztk::ios: the controls, objects with options as Tk widgets.
# SPDX-License-Identifier: BSD-2-Clause
#
# A label, a button, a switch, and a text field: each one is a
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

oo::class create ztk::ios::TextField {
    superclass ztk::ios::Object
    constructor {args} {
        next textfield [dict merge $::ztk::ios::viewOptions {-text {} -placeholder {} -secure 0 -enabled 1 -command {} -changecommand {}}] {-text} {*}$args
    }
}
