# ztk::android: native views of Android

The classes of `ztk::android` make the views of the Android framework from a script: a navigation stack with a toolbar and a back arrow, screens, labels, buttons, switches, text fields, and stacks. Each view is the real view of Android, in the theme of the device. It follows the dark mode and the font size of the system with no script, the keyboard of the phone types into a text field with each of its features, and TalkBack reads it.

The classes, their options, and their methods are those of [ztk::ios](ios.md), so the UI file of an app for iOS and the one for Android differ only in the namespace. This page gives each part, and where Android differs.

The namespace exists only in an app on Android. On a desktop and in the headless build, `namespace exists ztk::android` gives 0. Each example on this page runs on a phone or in the emulator with `ztk --android FILE` ([Android](../platforms/android/README.md)).

| Light | Dark |
|---|---|
| ![A Settings screen of Android: the title Settings in the toolbar, the label Name over a text field, the row Daily reminders with a switch, the button Save in the accent color, and the gray button About](../site/shots/android-native-settings-light.png) | ![The same screen in the dark mode of Android](../site/shots/android-native-settings-dark.png) |

The pictures show [`examples/android-settings.tcl`](../../examples/android-settings.tcl), with `ztk --android examples/android-settings.tcl`.

## The model

- A **screen** (`ztk::android::Screen`) is one page of the app. It has a column of views inside the margins of the screen, and the column scrolls when it is longer than the screen. A script makes a screen with `new`, or writes a subclass with the views and the methods of its page.
- A **navigation stack** (`ztk::android::NavigationStack`) shows one screen at a time, with the title of the screen in a toolbar at the top and a back arrow. `push` shows a screen, and the arrow, Back, or `pop` goes back. The screen that leaves runs its method `closed` and is destroyed.
- A **control** (`ztk::android::Label`, `Button`, `Switch`, `TextField`, and `Stack`) is an object with options, as a Tk widget: `configure`, `cget`, and `-command`. `add` on a screen or a stack makes a control and puts it in.
- `ztk::android::app root` shows a screen or a navigation stack over the Tk window of the app.

Each object is a TclOO object. `destroy` frees its view. A screen frees the controls of its `add` calls, and a navigation stack frees its screens.

A `-command` script runs in the global namespace, as a binding of Tk runs, with the object of the control appended. An error in it goes to `bgerror`, and the app goes on.

```tcl
set screen [ztk::android::Screen new -title Hello]
$screen add label -text "A screen of Android."
$screen add button -text "Tap me" -command {puts tapped}
ztk::android::app root [ztk::android::NavigationStack new $screen]
```

The views live on the main thread of Android, and the script runs on the thread of ztk. Each command of an object waits for the main thread, so its result is there when it returns, and a `-command` script runs in the event loop of Tcl, one at a time.

## ztk::android::app

```tcl
ztk::android::app root ?OBJECT?
```

`root OBJECT` shows a screen or a navigation stack over the whole Tk window of the app, in a window of its own. `root` with no object closes that window and shows the Tk window again. The Tk widgets keep their state while a native root shows.

Back in the window of the views goes to the root: a navigation stack goes back one screen, and at its root screen, or for a screen with no stack, the app goes to the background, as Back does for a Tk app.

| Error | When |
|---|---|
| `"OBJECT" is not a screen or a navigation stack` | The object is a control, or no TclOO object. |
| `unknown or ambiguous subcommand "SUB": must be root` | The subcommand is not `root`. |

## ztk::android::NavigationStack

```tcl
ztk::android::NavigationStack new ROOT ?-largeTitles BOOLEAN?
```

Makes a navigation stack with the screen `ROOT` at the bottom: a `Toolbar` with the title of the top screen, and under it the top screen. Each screen above the root has a back arrow in the toolbar.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-largeTitles` | boolean | 1 | Android has no large title, so the option keeps its value with no effect. It is here for a script of iOS. |

| Method | Result | What it does |
|---|---|---|
| `push SCREEN` | empty | Shows `SCREEN` on top. |
| `pop` | empty | Goes back to the screen under the top one. The top screen runs its method `closed` and is destroyed, as after Back or a tap on the arrow. |
| `screens` | list | The screens of the stack and of each `push`, the root first. |
| `configure`, `cget` | | As for each object, below. |

`destroy` frees the stack and each screen of `screens`.

| Error | When |
|---|---|
| `"OBJECT" is not a screen` | `ROOT` or the argument of `push` is no screen. |

## ztk::android::Screen

```tcl
ztk::android::Screen new ?-title TEXT?
```

Makes a screen: a `ScrollView` with a column of views (`LinearLayout`). The column has margins of 16 dp, and each view has the height that it needs, with 16 dp between views.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-title` | text | empty | The title in the toolbar of the navigation stack. |

| Method | Result | What it does |
|---|---|---|
| `add KIND ?OPTION VALUE ...?` | object | Makes a control of `KIND` with the options, puts it at the end of the column, and gives the object. `KIND` is `label`, `button`, `switch`, `textfield`, or `stack`. |
| `views` | list | The controls of `add`, in their order. |
| `push SCREEN` | empty | Shows `SCREEN` on the navigation stack of this screen. |
| `pop` | empty | Goes back to the screen under this one. |
| `navigationStack` | object | The navigation stack of the screen, or an empty string. |
| `closed` | empty | Runs when the screen leaves its navigation stack, before the screen is destroyed. The method of `Screen` is empty, and a subclass overrides it, for example to save what the user typed. |

A subclass makes its views in its constructor and has a method for each action:

```tcl
oo::class create Counter {
    superclass ztk::android::Screen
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
}
ztk::android::app root [ztk::android::NavigationStack new [Counter new]]
```

| Error | When |
|---|---|
| `bad kind "KIND": must be button, label, stack, switch, or textfield` | `add` has another kind. |
| `the screen is not on a navigation stack` | `push` or `pop` on a screen of no stack. |

## ztk::android::ListScreen

```tcl
ztk::android::ListScreen new ?-title TEXT? ?-style STYLE?
```

| Light | Dark |
|---|---|
| ![A list screen of Android with the title Fruit in the toolbar, the section Orchard with Apples, Pears, and Plums, and the section Berries with Cherries and Figs. Each row has a chevron](../site/shots/android-native-list-light.png) | ![The same list in the dark mode of Android](../site/shots/android-native-list-dark.png) |

The pictures show [`examples/android-list.tcl`](../../examples/android-list.tcl), the example below with a long tap that deletes a row after an alert, with `ztk --android examples/android-list.tcl`.

Makes a screen of rows in sections (`ListView`). The rows scroll, and Android asks the data source only for the rows on the screen. A list screen goes on a navigation stack as a screen does, and it has the methods `push`, `pop`, `navigationStack`, and `closed` of a screen.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-title` | text | empty | The title in the toolbar. |
| `-style` | `insetGrouped`, `grouped`, `plain` | `insetGrouped` | The look of the sections on iOS. A list of Android has one look, so each value gives the same list. Only `new` sets it. |

A subclass overrides the methods of its data source. Android calls each one when it needs the answer, and the answer goes back at once:

| Method | Result | What it does |
|---|---|---|
| `sections` | integer | The number of sections. The default is 1. |
| `rows SECTION` | integer | The number of rows of a section, from 0. The default is 0. |
| `title SECTION` | text | The title over a section, in small text. The default is an empty string: no title. |
| `cell SECTION ROW CELL` | | Fills a row with `$CELL configure`. |
| `select SECTION ROW` | | Runs at a tap on a row. |
| `actions SECTION ROW` | list | The actions of a row: a list of `{LABEL ?STYLE?}`, where `STYLE` is `normal` or `destructive`. A long tap on the row shows them in a menu. The default is an empty list: a long tap shows no menu. |
| `swiped SECTION ROW LABEL` | | Runs at a tap on an action of the menu, with its label. |

| Light | Dark |
|---|---|
| ![The menu of a long tap on the row Plums, with the action Delete, over the list](../site/shots/android-native-actions-light.png) | ![The same menu in the dark mode of Android](../site/shots/android-native-actions-dark.png) |

The other methods:

| Method | Result | What it does |
|---|---|---|
| `reload` | empty | Asks the data source again for each row, after a change of the data. |
| `invoke SECTION ROW` | empty | Runs `select`, as a tap on the row does. |
| `invokeAction SECTION ROW INDEX` | empty | Runs `swiped` for the action `INDEX` of `actions`, as a tap on it in the menu does. |

`CELL` is one object for each list: each call of `cell` changes the row of that call, so the method sets each option that the row shows. These are the options of `$CELL configure`:

| Option | Type | Default | What it does |
|---|---|---|---|
| `-text` | text | empty | The main text of the row. |
| `-detail` | text | empty | A second line of smaller text in a secondary color. |
| `-symbol` | name | none | A symbol of SF Symbols on iOS. Android has no image of that name, so the option has no effect. |
| `-accessory` | `none`, `disclosure`, `checkmark`, `detail` | `none` | The mark at the end of the row: `disclosure` (a chevron) for a row that opens a screen, `checkmark` for a chosen row, `detail` for a row with more information. |
| `-indent` | integer | 0 | The level of indent, as in an outline: 16 dp for each level. |

An error in a method of the data source goes to `bgerror`, and the list uses the default of the method.

```tcl
oo::class create Fruit {
    superclass ztk::android::ListScreen
    variable names
    constructor {} {
        set names {{Apples Pears Plums} {Cherries Figs}}
        next -title Fruit
    }
    method sections {} { llength $names }
    method rows {section} { llength [lindex $names $section] }
    method title {section} { lindex {Orchard Berries} $section }
    method cell {section row cell} {
        $cell configure -text [lindex $names $section $row] -accessory disclosure
    }
    method select {section row} {
        set name [lindex $names $section $row]
        set detail [ztk::android::Screen new -title $name]
        $detail add label -text "$name are in season."
        my push $detail
    }
}
ztk::android::app root [ztk::android::NavigationStack new [Fruit new]]
```

| Error | When |
|---|---|
| `-style of a list is set by new only` | `configure -style` after `new`. |
| `bad style "STYLE": must be grouped, insetGrouped, or plain` | `-style` has another value. |
| `unknown option "-OPTION": must be -accessory, -detail, -indent, -symbol, or -text` | `$CELL configure` has another option. |
| `no cell to change: change a cell in the method cell of the list` | The cell object is used outside of the method `cell`. |

## ztk::android::alert

```tcl
ztk::android::alert ?-title TEXT? ?-message TEXT? ?-style alert|sheet? ?-buttons LIST? ?-command SCRIPT?
```

Shows an alert (`AlertDialog`) over the window and gives its object at once. A tap on a button closes the alert, runs `-command` with the label of the button appended, and destroys the object. The alert shows over native screens and over the Tk window of the app.

| Light | Dark |
|---|---|
| ![An alert of Android over the Fruit list: the title Delete Plums?, the message Plums leave the list., and the buttons Cancel and Delete in red](../site/shots/android-native-alert-light.png) | ![The same alert in the dark mode of Android](../site/shots/android-native-alert-dark.png) |

The pictures show the alert of the long tap of [`examples/android-list.tcl`](../../examples/android-list.tcl).

| Option | Type | Default | What it does |
|---|---|---|---|
| `-title` | text | empty | The title. |
| `-message` | text | empty | The text under the title. An action sheet, and an alert of more than two buttons besides cancel, show their buttons as a list in place of the message. |
| `-style` | `alert`, `sheet` | `alert` | `alert` shows the buttons along the bottom of the dialog: the cancel button on the left and the last button on the right. `sheet` shows the buttons as a list of choices, with the cancel button under them. |
| `-buttons` | list | `{OK}` | The buttons, each one `{LABEL ?STYLE?}`. `STYLE` is `default`, `cancel`, or `destructive` (red, along the bottom). |
| `-command` | script | empty | Runs at a tap on a button, with the label of the button appended. |

A tap out of the alert does not close it: the script gets a button each time.

| Method | Result | What it does |
|---|---|---|
| `buttons` | list | The labels of the buttons, in their order. |
| `invoke INDEX` | empty | Closes the alert and runs `-command`, as a tap on the button `INDEX` does. |

```tcl
ztk::android::alert -title "Delete Plums?" -message "Plums leave the list." \
    -buttons {{Cancel cancel} {Delete destructive}} \
    -command {apply {{label} {if {$label eq "Delete"} {puts deleted}}}}
```

| Error | When |
|---|---|
| `unknown option "-OPTION": must be -buttons, -command, -message, -style, or -title` | Another option. |
| `bad style "STYLE": must be alert or sheet` | `-style` has another value. |
| `bad button style "STYLE": must be cancel, default, or destructive` | A button has another style. |
| `an alert needs a button` | `-buttons` is an empty list. |

## The options and methods of each object

Each object of `ztk::android` has these methods:

| Method | Result | What it does |
|---|---|---|
| `configure ?OPTION VALUE ...?` | empty | Sets the options. |
| `configure OPTION` | list | Gives `{OPTION DEFAULT VALUE}`. |
| `configure` | list | Gives that list for each option. |
| `cget OPTION` | value | Gives the value of the option. For the text of a text field and the state of a switch, it gives the value on the screen, after the changes of the user. |
| `destroy` | empty | Frees the object and its view. |

Each control (each object but a screen and a navigation stack) has these options:

| Option | Type | Default | What it does |
|---|---|---|---|
| `-hidden` | boolean | 0 | 1 hides the view, and its column or row closes the gap. |
| `-accessibilityLabel` | text | empty | The name that TalkBack reads (the content description of the view). Set it for a control with no text. |
| `-accessibilityHint` | text | empty | Android has no hint for a view, so the option keeps its value with no effect. TalkBack reads the `-placeholder` of a text field. |

| Error | When |
|---|---|
| `unknown option "-OPTION": must be ...` | The class has no such option. The message lists the options. |
| `value for "-OPTION" missing` | `configure` has an option with no value. |
| `expected boolean value but got "VALUE"` | A boolean option has another value. |

## ztk::android::Label

```tcl
ztk::android::Label new ?OPTION VALUE ...?
$screen add label ?OPTION VALUE ...?
```

A text (`TextView`). The text wraps at the width of its column.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-text` | text | empty | The text. |
| `-font` | text style | `body` | A text style of the table below. The size is in sp, so it follows the font size of the system. |
| `-color` | color | `label` | A color name of the table below, or `#RRGGBB`. The names of the theme change with the dark mode. |
| `-lines` | integer | 0 | The most lines of the text. 0 is no limit. |
| `-align` | `natural`, `left`, `center`, `right` | `natural` | The alignment of the text. `natural` and `left` follow the direction of the language; `right` is the other side. |

The text styles have the names of iOS and the sizes of the type scale of Material:

| `-font` | Size | Weight |
|---|---|---|
| `largeTitle` | 32 sp | regular |
| `title` | 28 sp | regular |
| `title2` | 24 sp | regular |
| `title3` | 22 sp | regular |
| `headline` | 16 sp | medium |
| `body` | 16 sp | regular |
| `callout` | 15 sp | regular |
| `subheadline` | 14 sp | regular |
| `footnote` | 13 sp | regular |
| `caption` | 12 sp | regular |
| `caption2` | 11 sp | medium |

The colors:

| `-color` | Color |
|---|---|
| `label`, `secondaryLabel`, `tertiaryLabel`, `placeholderText` | The colors of text of the theme (`textColorPrimary`, `textColorSecondary`, `textColorTertiary`, `textColorHint`), light or dark with the mode |
| `tint` | The accent color of the theme (`colorAccent`) |
| `systemBackground` | The color of the window of the theme (`colorBackground`) |
| `systemBlue`, `systemRed`, `systemGreen`, `systemOrange`, `systemYellow`, `systemPink`, `systemPurple`, `systemTeal`, `systemIndigo`, `systemGray`, `black`, `white` | The same color in each mode |

| Error | When |
|---|---|
| `bad font "NAME": must be ...` | The text style is unknown. |
| `bad color "NAME": must be a color of the system, such as label or systemBlue, or #RRGGBB` | The name is in neither table. |

## ztk::android::Button

```tcl
ztk::android::Button new ?OPTION VALUE ...?
$screen add button ?OPTION VALUE ...?
```

A button (`Button`), with its text as it is written: Android shows the text of a button of the theme in capitals, and ztk turns that off.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-text` | text | empty | The title. |
| `-style` | `filled`, `tinted`, `gray`, `plain`, `bordered` | `filled` | The look of the button: `filled` is the accent color of the theme with the color of the window as its text, for the main action of a screen; `tinted` is a light accent with the text in the accent; `gray` and `bordered` are the button of the theme; `plain` is the text in the accent with no background, for a link. |
| `-enabled` | boolean | 1 | 0 dims the button, and it ignores taps. |
| `-command` | script | empty | Runs at a tap, with the button appended. |

`invoke` runs the action as a tap does.

## ztk::android::Switch

```tcl
ztk::android::Switch new ?OPTION VALUE ...?
$stack add switch ?OPTION VALUE ...?
```

An on and off switch (`Switch`). Put it in a horizontal stack with a label.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-on` | boolean | 0 | The state. `cget -on` gives the state after the taps of the user. A change with `configure` runs no `-command`. |
| `-enabled` | boolean | 1 | 0 dims the switch, and it ignores taps. |
| `-command` | script | empty | Runs after the user changes the state, with the switch appended. |

`invoke` changes the state and runs `-command`, as a tap does.

## ztk::android::TextField

```tcl
ztk::android::TextField new ?OPTION VALUE ...?
$screen add textfield ?OPTION VALUE ...?
```

A field of one line of text (`EditText`) with the line of the theme under it. A tap opens the keyboard of the phone, with its suggestions, its corrections, and each language that it types, and the done key of the keyboard closes it.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-text` | text | empty | The text. `cget -text` gives the text that the user typed. |
| `-placeholder` | text | empty | The gray text of an empty field (its hint). |
| `-secure` | boolean | 0 | 1 hides the text, for a password. |
| `-enabled` | boolean | 1 | 0 dims the field, and it ignores taps. |
| `-command` | script | empty | Runs at the done key, with the field appended. |
| `-changecommand` | script | empty | Runs at each change of the text, with the field appended. A change with `configure -text` runs it too. |

`invoke` runs the action of the done key.

## ztk::android::Stack

```tcl
ztk::android::Stack new ?OPTION VALUE ...?
$screen add stack ?OPTION VALUE ...?
```

A row or a column of views (`LinearLayout`). It has the methods `add` and `views` of a screen, and it frees the controls of its `add` calls.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-axis` | `vertical`, `horizontal` | `vertical` | A column or a row. |
| `-spacing` | number | 8 | The dp between views. |
| `-alignment` | `fill`, `leading`, `center`, `trailing` | `fill` | The place of each view across the axis. `fill` gives each view of a column the width of the column, and each view of a row the height of the row. |

```tcl
set row [$screen add stack -axis horizontal -spacing 12]
$row add label -text "Wi-Fi"
$row add switch -on 1 -command {apply {{sw} {puts [$sw cget -on]}}}
```

## Limits

These parts come in later steps of [the design](https://github.com/beetlebugorg/ztk/blob/main/docs/dev/native-mobile-ui.md):

- Tabs, sheets with a screen, and a Tk canvas inside a screen.
- A push and a pop show the new screen with no slide.
- When the system ends the activity and makes a new one in the same process, the window of the views goes with the old activity. Show the root again in `<<AppForeground>>`.
- A change of the dark mode while a native root shows changes the views at the next start of the app: Android gives a view the colors of the theme when it makes the view.
