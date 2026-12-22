# Android

ztk runs a Tcl script as an app on an Android phone or tablet, with Android 10 or later, on arm64 and x86-64. The script builds the screens of the app from the real views of Android: a toolbar with a back arrow, lists, tabs, text fields, switches, pickers, and alerts, in the theme of the device. The Tk widgets work too, so a Tk script runs on the phone with no change.

| A screen | Tabs | A date picker |
|---|---|---|
| ![A Settings screen of Android: the title Settings in the toolbar, a text field, a switch, and the buttons Save and About](../../site/shots/android-native-settings-light.png) | ![A tab screen: the list Notes, and the tab bar with Notes and Settings](../../site/shots/android-native-tabs-light.png) | ![A screen Reminder with the calendar of November 2026 in the page](../../site/shots/android-native-date-dark.png) |

## Native screens and controls

The classes of [`ztk::android`](../../commands/android/README.md) make the views of the Android framework. They follow the dark mode and the font size of the system, the keyboard of the phone types into their text fields, and TalkBack reads them. They have the classes and the options of [`ztk::ios`](../../commands/ios/README.md), so one script runs on both phones with only the namespace changed.

A screen is a column of controls, and a navigation stack shows it with a toolbar:

```tcl
set screen [ztk::android::Screen new -title Settings]
$screen add label -text "Name" -font headline
set name [$screen add textfield -placeholder "Your name"]
set row [$screen add stack -axis horizontal -spacing 12]
$row add label -text "Daily reminders"
$row add switch -on 1
$screen add button -text "Save" -command {apply {{b} {puts saved}}}
ztk::android::app root [ztk::android::NavigationStack new $screen]
```

The namespace exists only in an app on Android, so a script that also runs elsewhere tests it first: `if {[namespace exists ztk::android]} { ... }`.

### Screens and navigation

| Class | What it makes |
|---|---|
| [`NavigationStack`](../../commands/android/navigationstack.md) | A toolbar with the title of the top screen and a back arrow. `push` and `pop` change the screen, and Back pops. |
| [`Screen`](../../commands/android/screen.md) | A column of controls that scrolls. |
| [`TabScreen`](../../commands/android/tabscreen.md) | Tabs with a bar at the bottom, each a screen or a navigation stack. |
| [`ztk::android::app`](../../commands/android/app.md) | Shows a screen, a stack, or tabs in place of the Tk window, and the Tk window again. |

### Lists and search

A [list screen](../../commands/android/listscreen.md) gets its rows from the methods of a subclass: `sections`, `rows`, `title`, and `cell`, and `select` at a tap. A long tap shows the actions of a row, and `-search 1` puts a search field over the rows.

| A list | The actions of a row | A search |
|---|---|---|
| ![The list Fruit](../../site/shots/android-native-list-light.png) | ![The menu of a long tap on the row Plums, with Delete in red](../../site/shots/android-native-actions-light.png) | ![The list Names with the text al in the search field, and the row Alan](../../site/shots/android-native-names-light.png) |

```tcl
oo::class create Fruit {
    superclass ztk::android::ListScreen
    constructor {} { next -title Fruit }
    method rows {section} { return 3 }
    method cell {section row cell} {
        $cell configure -text [lindex {Apples Pears Plums} $row] -accessory disclosure
    }
    method select {section row} { puts "picked row $row" }
}
ztk::android::app root [ztk::android::NavigationStack new [Fruit new]]
```

### Controls and text

| Class | What it makes |
|---|---|
| [`Label`](../../commands/android/label.md), [`Button`](../../commands/android/button.md), [`Switch`](../../commands/android/switch.md) | A text, a button with the styles of iOS, and an on and off switch. |
| [`TextField`](../../commands/android/textfield.md), [`TextView`](../../commands/android/textview.md) | A field of one line, and a text of many lines, each with an optional row of buttons over the keyboard. |
| [`Image`](../../commands/android/image.md) | A Tk photo at the width of the column, or at a height in dp. |
| [`Segmented`](../../commands/android/segmented.md), [`Picker`](../../commands/android/picker.md) | One item of a few as a row of buttons, or one item of a list in a drop-down list. |
| [`Stack`](../../commands/android/stack.md) | A row or a column of controls. |
| [`DatePicker`](../../commands/android/datepicker.md) | A date, a time, or both: a field that opens the calendar or the clock, or the calendar in the page. |

| A text view | A date picker |
|---|---|
| ![A text view with the buttons Outdent, Indent, and Done over the keyboard](../../site/shots/android-native-note-light.png) | ![The calendar of November 2026 in the page, and a field of the time](../../site/shots/android-native-date-light.png) |

### Alerts and the photo picker

[`ztk::android::alert`](../../commands/android/alert.md) shows an alert or a list of choices, and runs a script with the button that the user taps. [`ztk::android::photos`](../../commands/android/photos.md) shows the photo picker of the system, which needs no permission, and gives the script copies of the picked photos.

| An alert | The photo picker |
|---|---|
| ![An alert Delete Plums? with the buttons Cancel and Delete](../../site/shots/android-native-alert-light.png) | ![The photo picker of Android over the app, with one photo checked](../../site/shots/android-native-photos-light.png) |

```tcl
ztk::android::alert -title "Delete Plums?" -message "Plums leave the list." \
    -buttons {{Cancel cancel} {Delete destructive}} \
    -command {apply {{label} {puts "tapped $label"}}}
ztk::android::photos -limit 4 -command {apply {{files} {puts "picked [llength $files]"}}}
```

[Android features](features.md#native-views-of-android) has more on the native views, and [`ztk::android`](../../commands/android/README.md) has each class with pictures in light and dark.

## Tk widgets work too

The same Tk script that runs on a desktop with `ztk main.tcl` runs on the phone, so you can write and try it on the computer first. A native screen and the Tk window can be in one app: `ztk::android::app root` with no object shows the Tk window again.

<!-- figure: android-gallery | The widget gallery on an Android phone in portrait: buttons, an entry, check and radio buttons, a listbox, a notebook, a menubutton, a scale over a progressbar, and a text widget | The widget gallery on Android: `ztk --android examples/platform-gallery.tcl`. -->

On the phone:

- The window `.` fills the screen, and the widgets stay inside the system bars with `tk insets` ([Insets](../phones.md#insets)).
- A tap is a click, a drag is a drag of button 1, and a long tap opens a context menu.
- The soft keyboard opens when an entry or a text widget gets the focus.
- The theme follows the light and the dark mode of Android, and the named fonts follow the font size of the system.

[Widgets on Android](widgets.md) and [Menus on Android](menus.md) have the details, and [Touch and the screen](../phones.md) has the parts that Android and iOS share: touch, the soft keyboard, the insets, the size of text, and the life of the app.

## What you need

The build and `ztk bundle` need no Android Studio, Gradle, Java, or Android SDK. The app is a native activity. The APK has a small file of Java classes for the views of Android, which ztk writes with no Java tools. Windows, macOS, and Linux can each build it.

| To | You need |
|---|---|
| Build ztk and its Android runtime | Zig 0.17.0, and the Android NDK in `ANDROID_NDK_HOME`. This section uses NDK r28c. |
| Write an APK | The `ztk` program, and the runtime of the target next to it |
| Install and run the app | `adb` of the Android platform-tools, and a phone with USB debugging on, or the emulator |

## The pages of this section

1. [Install](install.md): build ztk and the Android runtime.
2. [Develop](develop.md): run on a phone or the emulator, see the log, make and sign the APK.
3. [Android features](features.md): the native views, the renderer, the files of the app, the life of the app, and the manifest.
4. [Widgets](widgets.md): the Tk widgets on a phone: the soft keyboard, the screen, and Back.
5. [Menus](menus.md): Tk menus by touch, and what replaces a menu bar.
6. [Limits](limits.md): what does not work on Android.
