# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The icons of the window: one image of the type icon for each name, a
#! path of SVG on a grid of 24 units, stroked with round ends. An icon
#! takes the color of the text of the widget that shows it, so one icon
#! follows the light and the dark scheme, a hover, and a disabled button.
#!
#!   icons::init        makes the images; call it once, before the widgets
#!   icons::of NAME     the image of a name, such as back or close

namespace eval icons {
    variable paths {
        back      "M19 12H5M11 6l-6 6 6 6"
        forward   "M5 12h14M13 6l6 6-6 6"
        reload    "M19 12a7 7 0 1 1-2.05-4.95M19 4v4h-4"
        home      "M4 11l8-7 8 7M6 9.5V20h12V9.5M10 20v-6h4v6"
        star      "M12 3.5l2.6 5.3 5.9.9-4.25 4.1 1 5.8L12 16.9l-5.25 2.7 1-5.8L3.5 9.7l5.9-.9z"
        downloads "M12 4v11M7 10l5 5 5-5M5 20h14"
        history   "M12 7v5l3 2M20 12a8 8 0 1 1-16 0 8 8 0 0 1 16 0z"
        share     "M12 15V4M8 8l4-4 4 4M6 12v8h12v-8"
        menu      "M4 7h16M4 12h16M4 17h16"
        close     "M7 7l10 10M17 7L7 17"
        plus      "M12 5v14M5 12h14"
        down      "M6 9l6 6 6-6"
        more      "M6 7l5 5-5 5M13 7l5 5-5 5"
        search    "M10.5 17a6.5 6.5 0 1 1 0-13 6.5 6.5 0 0 1 0 13zM15.5 15.5L20 20"
        page      "M6 3h8l4 4v14H6zM14 3v4h4"
        grip      "M9 6h.01M15 6h.01M9 12h.01M15 12h.01M9 18h.01M15 18h.01"
    }
}

proc icons::init {} {
    variable paths
    foreach {name d} $paths {
        image create icon icon-$name -data $d -size 16 -stroke 1.75
    }
    # The star of a page in the bookmarks: the same path, filled.
    image create icon icon-star-on -data [dict get $paths star] -size 16
    # The close button of a tab is smaller than the icons of the toolbar.
    image create icon icon-close-small -data [dict get $paths close] -size 12 -stroke 2
}

proc icons::of {name} {
    return icon-$name
}
