# The form of a trail: its map, its name in a text field, its level in a
# segmented control, the date of the walk, a switch for the offline map,
# and a button at the bottom that starts the walk.
oo::class create TrailForm {
    superclass ztk::android::Screen
    variable name level offline
    constructor {trail} {
        lassign $trail title detail symbol climb
        next -title $title
        set n [lsearch -exact -index 0 $::trails::list $title]
        # The map: the width of the column in dp, at 2 pixels a dp, as the column.
        set map [trailmap::photo map[incr ::trails::maps] 716 340 2 \
            [expr {[ztk::style scheme] eq "dark"}] [trails::path $n]]
        my add image -image $map -fit fill -height 170
        my add label -text "$detail · $climb m up" -font subheadline -color secondaryLabel
        my add label -text Name -font headline
        set name [my add textfield -text $title -placeholder "Trail name"]
        my add label -text Level -font headline
        set level [my add segmented -items {Easy Moderate Hard} -selected 1]
        set row [my add stack -axis horizontal -spacing 12]
        $row add label -text Date
        # 14 June 2026, 09:00 UTC, in seconds: the script reads no clock.
        $row add datepicker -date 1781427600
        set row [my add stack -axis horizontal -spacing 12]
        $row add label -text "Offline map"
        set offline [$row add switch -on 1]
        my add label -text "The map of the trail stays on the phone." -font footnote -color secondaryLabel
        my add button -text "Start the walk" -style filled
    }
    method name {} { return $name }
}
