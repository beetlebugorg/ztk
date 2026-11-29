# ztk::ios: native views of iOS

The classes of `ztk::ios` make the views of UIKit from a script: a navigation stack with a navigation bar and a back button, screens, labels, buttons, switches, text fields, and stacks. Each view is the real view of iOS. It follows the dark mode, the size of text of Dynamic Type, and the safe areas with no script, and VoiceOver reads it.

The namespace exists only in an app on iOS. On a desktop and in the headless build, `namespace exists ztk::ios` gives 0. Each example on this page runs in the iOS Simulator with `ztk --ios FILE` ([iOS](../platforms/ios/README.md)).

| Light | Dark |
|---|---|
| ![A Settings screen of iOS: the large title Settings, the label Name over a text field, the row Daily reminders with a switch, the blue button Save, and the gray button About](../site/shots/ios-native-settings-light.png) | ![The same screen in the dark mode of iOS](../site/shots/ios-native-settings-dark.png) |

The pictures show [`examples/ios-settings.tcl`](../../examples/ios-settings.tcl), with `ztk --ios examples/ios-settings.tcl`.

## The model

- A **screen** (`ztk::ios::Screen`) is one page of the app. It has a column of views along the margins of the safe area. A script makes a screen with `new`, or writes a subclass with the views and the methods of its page.
- A **list screen** (`ztk::ios::ListScreen`) is a page of rows in sections, as the lists of Settings. A subclass gives the rows with its methods `sections`, `rows`, `title`, `cell`, and `select`.
- A **navigation stack** (`ztk::ios::NavigationStack`) shows one screen at a time, with the title of the screen in a bar at the top and a back button. `push` shows a screen, and the back button, a swipe from the left edge, or `pop` goes back. The screen that leaves runs its method `closed` and is destroyed.
- A **control** (`ztk::ios::Label`, `Button`, `Switch`, `TextField`, and `Stack`) is an object with options, as a Tk widget: `configure`, `cget`, and `-command`. `add` on a screen or a stack makes a control and puts it in.
- A **tab screen** (`ztk::ios::TabScreen`) shows one of its tabs at a time, with a tab bar at the bottom. Each tab is a screen or a navigation stack.
- `ztk::ios::app root` shows a screen, a navigation stack, or a tab screen in place of the Tk window of the app.
- `ztk::ios::alert` shows an alert or an action sheet over the window, over native screens or over Tk.

Each object is a TclOO object. `destroy` frees its view. A screen frees the controls of its `add` calls, and a navigation stack frees its screens.

A `-command` script runs in the global namespace, as a binding of Tk runs, with the object of the control appended. An error in it goes to `bgerror`, and the app goes on.

```tcl
set screen [ztk::ios::Screen new -title Hello]
$screen add label -text "A screen of iOS."
$screen add button -text "Tap me" -command {puts tapped}
ztk::ios::app root [ztk::ios::NavigationStack new $screen]
```

## ztk::ios::app

```tcl
ztk::ios::app root ?OBJECT?
```

`root OBJECT` shows a screen, a navigation stack, or a tab screen as the whole window of the app, in place of the Tk window. `root` with no object shows the Tk window again. The Tk widgets keep their state while a native root shows.

| Error | When |
|---|---|
| `"OBJECT" is not a screen, a navigation stack, or a tab screen` | The object is a control, or no TclOO object. |
| `unknown or ambiguous subcommand "SUB": must be root` | The subcommand is not `root`. |

## ztk::ios::NavigationStack

```tcl
ztk::ios::NavigationStack new ROOT ?-largeTitles BOOLEAN?
```

Makes a navigation stack (`UINavigationController`) with the screen `ROOT` at the bottom. The bar at the top shows the title of the top screen, large while the screen is at its top, and a back button on each screen above the root.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-largeTitles` | boolean | 1 | 1 shows the title of a screen in large type under the bar, as Settings and Mail do. 0 shows it small, in the bar. |

| Method | Result | What it does |
|---|---|---|
| `push SCREEN` | empty | Shows `SCREEN` on top, with the slide of the system. |
| `pop` | empty | Goes back to the screen under the top one. When the animation ends, the top screen runs its method `closed` and is destroyed, as after a tap on the back button. |
| `screens` | list | The screens on the stack, the root first. |
| `configure`, `cget` | | As for each object, below. |

`destroy` frees the stack and each screen of `screens`.

| Error | When |
|---|---|
| `"OBJECT" is not a screen` | `ROOT` or the argument of `push` is no screen. |

## ztk::ios::TabScreen

```tcl
ztk::ios::TabScreen new ?-command SCRIPT?
```

Makes a tab screen (`UITabBarController`). It shows one tab at a time. An iPhone has the tab bar at the bottom, and an iPad has a bar at the top or a sidebar. The tab screen owns its tabs, and its `destroy` frees them.

| Light | Dark |
|---|---|
| ![A tab screen of iOS: the list Notes with three notes, and the tab bar with the tabs Notes and Settings at the bottom](../site/shots/ios-native-tabs-light.png) | ![The same tab screen in the dark mode of iOS](../site/shots/ios-native-tabs-dark.png) |

The pictures show [`examples/ios-tabs.tcl`](../../examples/ios-tabs.tcl), with `ztk --ios examples/ios-tabs.tcl`.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-selected` | integer | 0 | The index of the tab that shows. `cget -selected` gives the tab after the taps of the user. |
| `-command` | script | empty | Runs at a tap on a tab, with the tab screen appended. A change of `-selected` by the script does not run it. |

| Method | Result | What it does |
|---|---|---|
| `add CHILD ?-title TEXT? ?-symbol NAME?` | `CHILD` | Puts a screen or a navigation stack in the next tab. `-title` is the text under the symbol of the tab, and `-symbol` a symbol of SF Symbols, such as `calendar` or `gear`. |
| `tabs` | list | The screens and navigation stacks of the tabs, in their order. |
| `invoke INDEX` | empty | Shows the tab `INDEX` and runs `-command`, as a tap does. |

```tcl
set tabs [ztk::ios::TabScreen new]
$tabs add [ztk::ios::NavigationStack new [ztk::ios::Screen new -title Notes]] -title Notes -symbol note.text
$tabs add [ztk::ios::NavigationStack new [ztk::ios::Screen new -title Settings]] -title Settings -symbol gear
ztk::ios::app root $tabs
```

| Error | When |
|---|---|
| `"OBJECT" is not a screen or a navigation stack` | The argument of `add` is a control or another tab screen. |
| `unknown option "-OPTION": must be -symbol or -title` | `add` has another option. |
| `no symbol "NAME" of the system` | `-symbol` names no symbol of SF Symbols. |
| `no tab N: the tab screen has M tabs` | `-selected` is out of range. |

## ztk::ios::Screen

```tcl
ztk::ios::Screen new ?-title TEXT?
```

Makes a screen (`UIViewController`) with a column of views. The column starts at the top margin of the safe area and fills the width between the margins. Each view has the height that it needs, with 16 points between views. A column longer than the screen scrolls, and the screen ends at the top of the soft keyboard, so the text field with the focus stays in view.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-title` | text | empty | The title in the navigation bar, and the text of the back button of the screen above it. |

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
    superclass ztk::ios::Screen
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
ztk::ios::app root [ztk::ios::NavigationStack new [Counter new]]
```

| Error | When |
|---|---|
| `bad kind "KIND": must be button, label, stack, switch, or textfield` | `add` has another kind. |
| `the screen is not on a navigation stack` | `push` or `pop` on a screen of no stack. |

## ztk::ios::ListScreen

```tcl
ztk::ios::ListScreen new ?-title TEXT? ?-style STYLE?
```

| Light | Dark |
|---|---|
| ![A list screen of iOS with the large title Fruit, the section Orchard with Apples, Pears, and Plums, and the section Berries with Cherries and Figs. Each row has a leaf symbol and a chevron](../site/shots/ios-native-list-light.png) | ![The same list in the dark mode of iOS](../site/shots/ios-native-list-dark.png) |

The pictures show [`examples/ios-list.tcl`](../../examples/ios-list.tcl), the example below with a swipe action that deletes a row after an alert, with `ztk --ios examples/ios-list.tcl`.

Makes a screen of rows in sections (`UITableView`). The rows scroll, and UIKit asks the data source only for the rows on the screen, so a list of many rows costs as much as the rows that the user sees. A list screen goes on a navigation stack as a screen does, and it has the methods `push`, `pop`, `navigationStack`, and `closed` of a screen.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-title` | text | empty | The title in the navigation bar. |
| `-style` | `insetGrouped`, `grouped`, `plain` | `insetGrouped` | The look of the sections: `insetGrouped` as Settings, `grouped` with sections from edge to edge, `plain` with no gap between sections. Only `new` sets it. |

A subclass overrides the methods of its data source. UIKit calls each one when it needs the answer, and the answer goes back at once:

| Method | Result | What it does |
|---|---|---|
| `sections` | integer | The number of sections. The default is 1. |
| `rows SECTION` | integer | The number of rows of a section, from 0. The default is 0. |
| `title SECTION` | text | The title over a section. The default is an empty string: no title. |
| `cell SECTION ROW CELL` | | Fills a row with `$CELL configure`. |
| `select SECTION ROW` | | Runs at a tap on a row. |
| `actions SECTION ROW` | list | The swipe actions of a row: a list of `{LABEL ?STYLE?}`, where `STYLE` is `normal` (gray) or `destructive` (red). A swipe to the left shows them, the first one at the right edge. The default is an empty list: no swipe. |
| `swiped SECTION ROW LABEL` | | Runs at a tap on a swipe action, with its label. The row closes after the method. |

The other methods:

| Method | Result | What it does |
|---|---|---|
| `reload` | empty | Asks the data source again for each row on the screen, after a change of the data. |
| `invoke SECTION ROW` | empty | Runs `select`, as a tap on the row does. |
| `invokeAction SECTION ROW INDEX` | empty | Runs `swiped` for the swipe action `INDEX` of `actions`, as a tap on it does. |

`CELL` is one object for each list: each call of `cell` changes the row of that call. UIKit reuses the rows that scroll out of the screen, so the method sets each option that the row shows. These are the options of `$CELL configure`:

| Option | Type | Default | What it does |
|---|---|---|---|
| `-text` | text | empty | The main text of the row. |
| `-detail` | text | empty | A second line of smaller text in a secondary color. |
| `-symbol` | name | none | A symbol of SF Symbols before the text, such as `folder` or `star.fill`. An empty string shows no symbol. |
| `-accessory` | `none`, `disclosure`, `checkmark`, `detail` | `none` | The mark at the end of the row: `disclosure` (a chevron) for a row that opens a screen, `checkmark` for a chosen row. |
| `-indent` | integer | 0 | The level of indent, as in an outline. |

An error in a method of the data source goes to `bgerror`, and the list uses the default of the method.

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
    method select {section row} {
        set name [lindex $names $section $row]
        set detail [ztk::ios::Screen new -title $name]
        $detail add label -text "$name are in season."
        my push $detail
    }
}
ztk::ios::app root [ztk::ios::NavigationStack new [Fruit new]]
```

| Error | When |
|---|---|
| `-style of a list is set by new only` | `configure -style` after `new`. |
| `bad style "STYLE": must be grouped, insetGrouped, or plain` | `-style` has another value. |
| `unknown option "-OPTION": must be -accessory, -detail, -indent, -symbol, or -text` | `$CELL configure` has another option. |
| `no symbol "NAME" of the system` | `-symbol` names no symbol of SF Symbols. |
| `no cell to change: change a cell in the method cell of the list` | The cell object is used outside of the method `cell`. |

## ztk::ios::alert

```tcl
ztk::ios::alert ?-title TEXT? ?-message TEXT? ?-style alert|sheet? ?-buttons LIST? ?-command SCRIPT?
```

Shows an alert (`UIAlertController`) over the top screen of the window and gives its object at once. A tap on a button closes the alert, runs `-command` with the label of the button appended, and destroys the object. The alert shows over native screens and over the Tk window of the app.

| Light | Dark |
|---|---|
| ![An alert of iOS over the Fruit list: the title Delete Plums?, the message Plums leave the list., and the buttons Cancel and Delete in red](../site/shots/ios-native-alert-light.png) | ![The same alert in the dark mode of iOS](../site/shots/ios-native-alert-dark.png) |

The pictures show the alert of the swipe action of [`examples/ios-list.tcl`](../../examples/ios-list.tcl).

| Option | Type | Default | What it does |
|---|---|---|---|
| `-title` | text | empty | The title in bold. |
| `-message` | text | empty | The text under the title. |
| `-style` | `alert`, `sheet` | `alert` | `alert` shows a box in the middle of the screen. `sheet` shows an action sheet: a list of choices over the screen. |
| `-buttons` | list | `{OK}` | The buttons, each one `{LABEL ?STYLE?}`. `STYLE` is `default`, `cancel` (iOS puts it in its own place, and an action sheet shows it as a tap outside), or `destructive` (red). |
| `-command` | script | empty | Runs at a tap on a button, with the label of the button appended. |

| Method | Result | What it does |
|---|---|---|
| `buttons` | list | The labels of the buttons, in their order. |
| `invoke INDEX` | empty | Closes the alert and runs `-command`, as a tap on the button `INDEX` does. |

```tcl
ztk::ios::alert -title "Delete Plums?" -message "Plums leave the list." \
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

Each object of `ztk::ios` has these methods:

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
| `-hidden` | boolean | 0 | 1 hides the view, and a stack closes the gap. |
| `-accessibilityLabel` | text | empty | The name that VoiceOver reads. Set it for a control with no text. |
| `-accessibilityHint` | text | empty | What the control does, when the label does not say it. VoiceOver reads it after a pause. |

| Error | When |
|---|---|
| `unknown option "-OPTION": must be ...` | The class has no such option. The message lists the options. |
| `value for "-OPTION" missing` | `configure` has an option with no value. |
| `expected boolean value but got "VALUE"` | A boolean option has another value. |

## ztk::ios::Label

```tcl
ztk::ios::Label new ?OPTION VALUE ...?
$screen add label ?OPTION VALUE ...?
```

A text (`UILabel`). The text wraps at the width of its column.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-text` | text | empty | The text. |
| `-font` | text style | `body` | The text style of Dynamic Type: `largeTitle`, `title`, `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`, `footnote`, `caption`, or `caption2`. The size follows the setting of the system. |
| `-color` | color | `label` | A color of the system, such as `label`, `secondaryLabel`, `systemBlue`, or `systemRed`, or `#RRGGBB`. A color of the system changes with the dark mode. |
| `-lines` | integer | 0 | The most lines of the text. 0 is no limit. |
| `-align` | `natural`, `left`, `center`, `right` | `natural` | The alignment of the text. `natural` follows the direction of the language. |

| Error | When |
|---|---|
| `bad font "NAME": must be ...` | The text style is unknown. |
| `bad color "NAME": must be a color of the system, such as label or systemBlue, or #RRGGBB` | `UIColor` has no color of that name. |

## ztk::ios::Button

```tcl
ztk::ios::Button new ?OPTION VALUE ...?
$screen add button ?OPTION VALUE ...?
```

A button (`UIButton` with a configuration of iOS 15).

| Option | Type | Default | What it does |
|---|---|---|---|
| `-text` | text | empty | The title. |
| `-style` | `filled`, `tinted`, `gray`, `plain`, `bordered` | `filled` | The look of the button: `filled` for the main action of a screen, `tinted` and `gray` for other actions, `plain` for a link. |
| `-enabled` | boolean | 1 | 0 dims the button, and it ignores taps. |
| `-command` | script | empty | Runs at a tap, with the button appended. |

`invoke` runs the action as a tap does.

## ztk::ios::Switch

```tcl
ztk::ios::Switch new ?OPTION VALUE ...?
$stack add switch ?OPTION VALUE ...?
```

An on and off switch (`UISwitch`). Put it in a horizontal stack with a label.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-on` | boolean | 0 | The state. `cget -on` gives the state after the taps of the user. |
| `-enabled` | boolean | 1 | 0 dims the switch, and it ignores taps. |
| `-command` | script | empty | Runs after the user changes the state, with the switch appended. |

`invoke` changes the state and runs `-command`, as a tap does.

## ztk::ios::TextField

```tcl
ztk::ios::TextField new ?OPTION VALUE ...?
$screen add textfield ?OPTION VALUE ...?
```

A field of one line of text (`UITextField`) with a rounded border. A tap opens the soft keyboard, and Return closes it.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-text` | text | empty | The text. `cget -text` gives the text that the user typed. |
| `-placeholder` | text | empty | The gray text of an empty field. |
| `-secure` | boolean | 0 | 1 hides the text, for a password. |
| `-enabled` | boolean | 1 | 0 dims the field, and it ignores taps. |
| `-command` | script | empty | Runs at Return, with the field appended. |
| `-changecommand` | script | empty | Runs at each change of the text by the user, with the field appended. |

`invoke` runs the action of Return.

## ztk::ios::Stack

```tcl
ztk::ios::Stack new ?OPTION VALUE ...?
$screen add stack ?OPTION VALUE ...?
```

A row or a column of views (`UIStackView`). It has the methods `add` and `views` of a screen, and it frees the controls of its `add` calls.

| Option | Type | Default | What it does |
|---|---|---|---|
| `-axis` | `vertical`, `horizontal` | `vertical` | A column or a row. |
| `-spacing` | number | 8 | The points between views. |
| `-alignment` | `fill`, `leading`, `center`, `trailing` | `fill` | The place of each view across the axis. |

```tcl
set row [$screen add stack -axis horizontal -spacing 12]
$row add label -text "Wi-Fi"
$row add switch -on 1 -command {apply {{sw} {puts [$sw cget -on]}}}
```

## Limits

These parts come in later steps of [the design](https://github.com/beetlebugorg/ztk/blob/main/docs/dev/native-mobile-ui.md):

- Reorder and search in a list, sheets with a screen, and a Tk canvas inside a screen.
- Android: the same classes in `ztk::android`.
