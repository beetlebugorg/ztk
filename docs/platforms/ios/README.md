# iOS

ztk makes an app for the iPhone and the iPad from a Tcl script, with iOS 18 or later. The script builds its screens from the real views of UIKit: a navigation stack, lists, tabs, text, pickers, and alerts. They look and act as in each other iOS app, they follow the dark mode and Dynamic Type, and VoiceOver reads them. The Tk widgets of a desktop script also work on the phone, by touch, and a screen can show them next to the native views.

## Native screens and controls

The classes of `ztk::ios` make the views of UIKit. A script makes a screen, adds views to it, and puts it in a navigation stack. [`ztk::ios`](../../commands/ios/README.md) has each class, with its options and a picture.

### Screens and a navigation stack

<!-- figure: ios-native-settings | A Settings screen of iOS with a large title, a text field Your name, a row Daily reminders with a switch, and the buttons Save and About | A screen with a text field, a switch, and buttons: `examples/ios-settings.tcl`. -->

```tcl
set screen [ztk::ios::Screen new -title Settings]
$screen add label -text "Name" -font headline
$screen add textfield -placeholder "Your name"
set row [$screen add stack -axis horizontal -spacing 12]
$row add label -text "Daily reminders"
$row add switch -on 1
$screen add button -text "Save" -command {puts saved}
ztk::ios::app root [ztk::ios::NavigationStack new $screen]
```

A tap on a button can push another screen on the stack, and the back button of the bar goes back: [`NavigationStack`](../../commands/ios/navigationstack.md), [`Screen`](../../commands/ios/screen.md).

### Lists

<!-- figure: ios-native-list | A list of iOS with the sections Orchard and Berries and a row for each fruit, with a leaf symbol and a disclosure arrow | A list in sections: `examples/ios-list.tcl`. -->
<!-- figure: ios-native-names | A list of names with the reorder handles of the edit mode, and a search field at the bottom | Search and reorder: `examples/ios-names.tcl`. -->

A [`ListScreen`](../../commands/ios/listscreen.md) asks the script for its sections and rows, and gets each tap, swipe action, search, and reorder:

```tcl
oo::class create Fruit {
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
}
ztk::ios::app root [ztk::ios::NavigationStack new [Fruit new]]
```

### Tabs

<!-- figure: ios-native-tabs | A tab screen of iOS: a list of three notes, and the tabs Notes and Settings at the bottom | A tab screen: `examples/ios-tabs.tcl`. -->

A [`TabScreen`](../../commands/ios/tabscreen.md) shows a tab bar with the symbols of the system, and each tab has its own navigation stack:

```tcl
set tabs [ztk::ios::TabScreen new]
$tabs add [ztk::ios::NavigationStack new [ztk::ios::Screen new -title Notes]] -title Notes -symbol note.text
$tabs add [ztk::ios::NavigationStack new [ztk::ios::Screen new -title Settings]] -title Settings -symbol gear
ztk::ios::app root $tabs
```

### Text

<!-- figure: ios-native-note | A screen Block with a text view and the buttons Outdent, Indent, and Done over the keyboard | A text view with buttons over the keyboard: `examples/ios-note.tcl`. -->

A [`TextField`](../../commands/ios/textfield.md) has one line, and a [`TextView`](../../commands/ios/textview.md) many. Both are the text views of UIKit, with the keyboard of iOS, and both can have a row of buttons over the keyboard.

### Pickers

<!-- figure: ios-native-date | A screen Reminder with a calendar in the page and a compact field of the time | A date picker and a time picker: `examples/ios-date.tcl`. -->
<!-- figure: ios-native-photos | The photo picker of iOS: Select up to 4 photos, and a grid of photos | The photo picker: `examples/ios-photos.tcl`. -->

A [`DatePicker`](../../commands/ios/datepicker.md) picks a date, a time, or both, and [`ztk::ios::photos`](../../commands/ios/photos.md) shows the photo picker of iOS, which needs no permission:

```tcl
$screen add datepicker -style inline -command {apply {{p} {
    puts [clock format [$p cget -date] -format "%e %B %Y"]
}}}
ztk::ios::photos -limit 4 -command {apply {{files} {
    foreach f $files { image create photo -file $f }
}}}
```

### Alerts and the dialogs of Tk

<!-- figure: ios-native-alert | An alert of iOS over a list: Delete Plums?, with the buttons Cancel and Delete in red | An alert: `ztk::ios::alert`. -->
<!-- figure: ios-dialog-color | The color picker of iOS with the title Pen color | `tk_chooseColor` on iOS: `examples/ios-dialogs.tcl`. -->

[`ztk::ios::alert`](../../commands/ios/alert.md) shows an alert or an action sheet. The dialogs of Tk are the dialogs of iOS too: `tk_messageBox` shows an alert, `tk_chooseColor` the color picker, and `tk_getOpenFile` the document picker, so a Tk script needs no change ([the dialogs of Tk](features.md#the-dialogs-of-tk)).

### VoiceOver

VoiceOver reads each native view, with the options `-accessibilityLabel` and `-accessibilityHint`, and it also reads the Tk widgets and acts on them ([VoiceOver](features.md#voiceover)).

## Tk widgets work too

<!-- figure: ios-gallery | The widget gallery on an iPhone in portrait: buttons, an entry, check and radio buttons, a listbox, a notebook, a menubutton, a scale over a progressbar, and a text widget | The widget gallery in the iOS Simulator on an iPhone: `ztk --ios examples/platform-gallery.tcl`. -->
<!-- figure: ios-native-tkscreen | A screen Chart in a navigation stack, with a bar chart that a Tk canvas draws, and a button Show the numbers | A Tk canvas in a native screen: `examples/ios-tkscreen.tcl`. -->

The same Tk script runs on a desktop with `ztk main.tcl` and on a phone, so you can write and try it on the Mac first.

On the phone:

- The window `.` fills the screen, and the widgets stay inside the safe area with `tk insets` ([Insets](../phones.md#insets)).
- A tap is a click, and a drag is a drag of button 1.
- The soft keyboard opens when an entry or a text widget gets the focus.
- The theme follows the light and the dark mode of iOS, and the named fonts follow Dynamic Type.

[Touch and the screen](../phones.md) has the parts that iOS and Android share: touch, the soft keyboard, the insets, the size of text, and the life of the app.

A [`TkScreen`](../../commands/ios/tkscreen.md) puts the Tk window in a native screen, so one app mixes both: a navigation stack of native screens, with a Tk canvas for a chart.

```tcl
canvas .chart -background white
pack .chart -fill both -expand 1
set screen [ztk::ios::TkScreen new -title Chart]
ztk::ios::app root [ztk::ios::NavigationStack new $screen]
```

## What you need

Each step needs a Mac. The build of the iOS runtime needs the iOS SDK, the Simulator needs Xcode, and the signature of an app needs `codesign` of macOS.

| To | You need |
|---|---|
| Build ztk and its iOS runtime | A Mac, Zig 0.17.0, and Xcode for the iOS SDK |
| Run a script in the Simulator | Xcode with an iOS Simulator runtime |
| Make an app for an iPhone or an iPad | An Apple Development certificate in the keychain, and a development provisioning profile with an app ID that matches the id of the app |
| Install the app on a device | The device, with Developer Mode on, connected to the Mac |

## The pages of this section

1. [Install](install.md): build ztk and the iOS runtime.
2. [Develop](develop.md): run in the Simulator, see the output, make the app, and install it on a device.
3. [`ztk::ios`](../../commands/ios/README.md): the native screens and controls, class by class.
4. [Widgets](widgets.md): the Tk widgets on iOS: the soft keyboard, the screen, landscape, and the iPad.
5. [Menus](menus.md): menus by touch, and what replaces a menu bar.
6. [iOS features](features.md): the native views, the dialogs of Tk, the clipboard, VoiceOver, the renderer, the files of the app, the life of the app, and `Info.plist`.
7. [Limits](limits.md): what does not work on iOS.
