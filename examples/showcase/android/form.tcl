# The form of a trail: its name in a text field, its level in a
# segmented control, and a switch for the offline map.
oo::class create TrailForm {
    superclass ztk::android::Screen
    variable name level offline
    constructor {trail} {
        next -title $trail
        my add label -text Name -font headline
        set name [my add textfield -text $trail -placeholder "Trail name"]
        my add label -text Level -font headline
        set level [my add segmented -items {Easy Moderate Hard} -selected 1]
        set row [my add stack -axis horizontal -spacing 12]
        $row add label -text "Offline map"
        set offline [$row add switch -on 1]
        my add label -text "The map of the trail stays on the phone." -font footnote -color secondaryLabel
    }
    method name {} { return $name }
}
