# A settings screen with the native views of Android: a navigation stack, a
# form with a text field, a switch, and a button, and a detail screen.
# docs/commands/android/ shows it. Run it on a phone or in the emulator:
#
#   ztk --android examples/android-settings.tcl
# ztk only: it uses the Android screens of ztk::android. tests/shots.sh does not run it in wish.

oo::class create Settings {
    superclass ztk::android::Screen
    variable name reminders status
    constructor {} {
        next -title Settings
        my add label -text "Name" -font headline
        set name [my add textfield -placeholder "Your name" -command [list [self] save]]
        set row [my add stack -axis horizontal -spacing 12]
        $row add label -text "Daily reminders"
        set reminders [$row add switch -on 1 -command [list [self] remind]]
        my add button -text "Save" -command [list [self] save]
        my add button -text "About" -style gray -command [list [self] about]
        set status [my add label -text "" -font footnote -color secondaryLabel]
    }
    method save {control} {
        $status configure -text "Saved for [$name cget -text]."
    }
    method remind {sw} {
        $status configure -text [expr {[$sw cget -on] ? "Reminders are on." : "Reminders are off."}]
    }
    method about {button} {
        set about [ztk::android::Screen new -title About]
        $about add label -text "This screen is a ztk::android::Screen on the navigation stack. The arrow of the toolbar and Back go back."
        my push $about
    }
}

ztk::android::app root [ztk::android::NavigationStack new [Settings new]]
