# The icons of the tools and the commands: outline paths on a grid of
# 24, drawn as `image create icon` templates. A template draws in the
# color of the text of its widget, so one icon follows the light and the
# dark scheme and the selected tool.
namespace eval vector::icons {
    variable paths {
        select   "M6 3l12 9-5.5 1.2L9.5 19z"
        rect     "M4 6h16v12H4z"
        ellipse  "M12 5c4.4 0 8 3.1 8 7s-3.6 7-8 7-8-3.1-8-7 3.6-7 8-7z"
        line     "M5 19L19 5"
        polyline "M4 18l5-8 5 5 6-10"
        polygon  "M12 3l9 7-3.5 10h-11L3 10z"
        free     "M3 16c3-7 5-7 7-2s4 4 6-1 3-5 5-3"
        text     "M5 7V4h14v3M12 4v16M9 20h6"
        raise    "M12 20V7M6 12l6-6 6 6M5 3h14"
        lower    "M12 4v13M6 12l6 6 6-6M5 21h14"
        group    "M3 7V3h4M17 3h4v4M21 17v4h-4M7 21H3v-4M7 7h6v6H7zM11 11h6v6h-6z"
        ungroup  "M4 4h7v7H4zM13 13h7v7h-7z"
    }
}

# The icon NAME, made the first time.
proc vector::icons::get {name} {
    variable paths
    set img vector-icon-$name
    if {$img ni [image names]} {
        image create icon $img -data [dict get $paths $name] -size 18 -stroke 1.75
    }
    return $img
}
