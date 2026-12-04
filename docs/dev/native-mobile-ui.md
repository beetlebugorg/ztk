# Native UI on phones: the design

This page is the design of `ztk::ios::` and `ztk::android::`: commands that make the real views of UIKit and of Android from a Tcl script. It is for review before code. The Mac session wrote the iOS parts, and the Windows session checks and completes the Android parts.

A script that uses these commands builds an app that looks and acts as a native app: a navigation bar with a back button, a tab bar, lists with swipe actions, switches, text fields, alerts, and sheets. The widgets of Tk stay available beside them. The native commands exist only on their platform. They are no portable toolkit.

## Contents

1. [What exists today](#what-exists-today)
2. [The object model](#the-object-model)
3. [The common concepts](#the-common-concepts)
4. [Layout](#layout)
5. [Events](#events)
6. [Native views and Tk together](#native-views-and-tk-together)
7. [Threads](#threads)
8. [Lists with many rows](#lists-with-many-rows)
9. [Safe areas, dark mode, text size, accessibility, rotation](#safe-areas-dark-mode-text-size-accessibility-rotation)
10. [Lifetime and errors](#lifetime-and-errors)
11. [Capabilities](#capabilities)
12. [How the code reaches each system](#how-the-code-reaches-each-system)
13. [Tests, and the desktop](#tests-and-the-desktop)
14. [The developer path](#the-developer-path)
15. [The worked example: the outliner](#the-worked-example-the-outliner)
16. [The first slice](#the-first-slice)
17. [The documentation plan](#the-documentation-plan)
18. [Work items in order](#work-items-in-order)
19. [Open questions](#open-questions)

## What exists today

These facts limit the design. Each one comes from the code or from a run on 2026-11-29.

| Fact | Where |
|---|---|
| On iOS the interpreter runs on the main thread. The scene delegate starts the script from the run loop, and the event loop of Tcl runs `CFRunLoopRunInMode`. A call from Tcl to UIKit is a direct call. | `src/platform/ios/uikit.zig` (`run`, `pthread_main_np` check) |
| On Android ztk runs on a thread of its own. The callbacks of `NativeActivity` come on the main thread and go to the ztk thread through a pipe. A call to a `View` must go to the main thread. | `src/platform/android.zig` |
| ztk makes Objective-C classes at run time: `objc_allocateClassPair`, `class_addMethod`, `objc_registerClassPair`. The view of the UIKit backend is such a class, and it adopts `UIKeyInput`. | `src/sys/objc.zig` |
| ztk has no Objective-C block. An API with a block parameter, such as the handler of `UIAlertAction`, needs one. | |
| A listener of an Android view is a Java object, so the native UI on Android needs Java classes. Each APK of `ztk bundle` has a small `classes.dex` of listener classes, which ztk writes with no Android SDK (ztk#492). | `src/bundle/dex.zig`, `src/bundle/dexztk.zig` |
| ztk gives the system no accessibility tree on iOS or Android. `src/a11y.zig` makes the tree, and only desktop backends read it. A screen reader on a phone reads no Tk widget today. | `src/a11y.zig` |
| ztcl has TclOO with classes, `oo::define`, `oo::objdefine`, mixins, filters, `forward`, `unknown`, `next`, `my variable`, `info object`, and `info class`. It lacks the additions of Tcl 8.7 and 9.0: `callback`, `classvariable`, `link`, `private`, `property`, `oo::abstract`, and `oo::configurable` (ztcl#356). | the `ztcl` program, 9.1.0 |
| In a ReleaseFast `ztcl` on an M-series Mac, a call of a proc costs 84 ns, a call of a command prefix with `{*}` costs 140 ns, and a call of a method costs 111 ns. `[C new]` and `destroy` cost 48 µs together (ztcl#894: the destroy reads the full command table). | `tclsh` link to `ztcl` |
| `msgcat` is absent from ztk. | `package require msgcat` |

## The object model

The user asked for TclOO if it reads better. This section puts the same small app in three styles and picks one.

The app: a navigation stack with a list of fruit. A tap on a row pushes a detail screen with a switch.

### (a) TclOO classes that follow the native class tree

```tcl
oo::class create FruitList {
    superclass ztk::ios::TableViewController
    variable fruit
    constructor {} {
        next -style insetGrouped
        set fruit {Apples Pears Plums}
        my configure -title Fruit
    }
    method numberOfRows {section} {llength $fruit}
    method cell {section row cell} {
        $cell configure -text [lindex $fruit $row] -accessory disclosure
    }
    method didSelect {section row} {
        [my navigationController] push [Detail new [lindex $fruit $row]]
    }
}
oo::class create Detail {
    superclass ztk::ios::ViewController
    constructor {name} {next; my configure -title $name}
    method viewDidLoad {} {
        set sw [ztk::ios::Switch new -on 1 -action [callback changed]]
        my add $sw
    }
    method changed {sw} {puts "ripe: [$sw cget -on]"}
}
set nav [ztk::ios::NavigationController new [FruitList new]]
ztk::ios::window root $nav
```

### (b) Widget commands with path names, options, and bind

```tcl
ztk::ios::navigation .nav
ztk::ios::table .nav.fruit -title Fruit -style insetGrouped \
    -rows {llength $::fruit} -cell fruitCell
proc fruitCell {w row cell} {
    $cell configure -text [lindex $::fruit $row] -accessory disclosure
}
bind .nav.fruit <<Select>> {showFruit %r}
proc showFruit {row} {
    set name [lindex $::fruit $row]
    ztk::ios::screen .nav.detail -title $name
    ztk::ios::switch .nav.detail.ripe -on 1 -command {puts "ripe: [.nav.detail.ripe cget -on]"}
    ztk::ios::stack .nav.detail.ripe
    .nav push .nav.detail
}
set fruit {Apples Pears Plums}
.nav push .nav.fruit
ztk::ios::root .nav
```

### (c) A mix: objects for screens and data sources, options for views

```tcl
oo::class create FruitList {
    superclass ztk::ios::ListScreen
    variable fruit
    constructor {} {
        next -title Fruit -style insetGrouped
        set fruit {Apples Pears Plums}
    }
    # The data source and the delegate are methods of the class.
    method rows {section} {llength $fruit}
    method cell {section row cell} {
        $cell configure -text [lindex $fruit $row] -accessory disclosure
    }
    method select {section row} {
        my push [Detail new [lindex $fruit $row]]
    }
}
oo::class create Detail {
    superclass ztk::ios::Screen
    constructor {name} {
        next -title $name
        # A control is an object with options, as a Tk widget.
        set sw [my add switch -on 1 -command [list [self] changed]]
    }
    method changed {sw} {puts "ripe: [$sw cget -on]"}
}
ztk::ios::app root [ztk::ios::NavigationStack new [FruitList new]]
```

### The decision: (c)

| Point | (a) Native class tree | (b) Tk widget commands | (c) The mix |
|---|---|---|---|
| A data source or a delegate | A method of the class of the script. It reads as UIKit does. | A callback script for each part, with arguments. Five callbacks for one list are hard to read. | A method of the class of the script. |
| A control with one action | `-action [callback changed]`, and `callback` is absent from ztcl (ztcl#356). | `-command SCRIPT`, as in Tk. | `-command SCRIPT`, as in Tk. |
| Properties | Methods, or `configure`/`cget`. With a method for each property the reference has hundreds of methods. | `configure`/`cget`, as in Tk. | `configure`/`cget` on each object, as in Tk. |
| Lifetime | An object is freed by `destroy`. A parent does not free its children unless the base class does it. | `destroy .nav` frees the tree, as in Tk. | A screen owns its views and its child screens. `destroy` of a screen frees them. |
| Errors in a callback | The error info names the class and the method. | The error info names the binding script. | The error info names the class and the method. |
| The reference docs | A page for each class with a list of topics: properties, methods, events. This is the form of Apple's documentation. | A page for each command, as the Tk pages. | A class page for each screen class, and a widget page with options for each control. |
| Cost for each row of a long list | One method call (111 ns). | One callback call (140 ns). | One method call (111 ns). |
| What a Tk programmer expects | New. Subclassing to make a screen is not Tk. | Familiar. | Familiar for controls. New for screens. |
| The fit with each platform | Close to UIKit. Android has no class for a navigation stack, so the Android tree differs. | The same on both. | The same on both: a screen and a list screen are ztk concepts, and each maps to the native class. |
| ztcl today | Needs `callback` or a work-around. | Works today. | Works today with `[list [self] method]`. |

Reasons for (c):

- A list, a navigation, and a form have state and several callbacks each. A class keeps the state and the callbacks in one place, and a method reads better than a set of `-rows`, `-cell`, and `-select` scripts.
- A control has one or two events. For a control, `-command` and `configure` are shorter, and each Tk programmer knows them.
- A class page with topics is the form of documentation that the user asked for.
- (c) needs no change to ztcl before the first slice. `callback`, `property`, and `classvariable` (ztcl#356) make the code shorter later, and the design does not depend on them.

The classes of ztk are TclOO classes defined in Tcl, in a built-in module of ztk. Each method calls one low-level command in Zig, such as `ztk::ios::_view HANDLE set PROPERTY VALUE`. So ztk needs no API to define TclOO classes from Zig, and the low-level command is small and testable.

The two platforms use the same style and, where the concept is the same, the same class names and the same option names. Each platform has its own namespace, because the views differ: a script for both has one UI file for each.

## The common concepts

A script shares its logic and differs only in a small UI file for each platform. This table gives each concept, its ztk class, and the native class under it.

| Concept | ztk class or command | iOS (UIKit) | Android (framework, no library) |
|---|---|---|---|
| The app window | `app root SCREEN` | `UIWindow.rootViewController` | The content view of the activity, after `Window.takeSurface(null)` and `takeInputQueue(null)` give the window of `NativeActivity` back to the views |
| The look | the theme of the system | The system | `Theme.DeviceDefault.DayNight` in the manifest: the look of the device, light and dark |
| A screen | `Screen` | `UIViewController` | A `FrameLayout` that ztk manages as a screen |
| A navigation stack | `NavigationStack` with `push`, `pop`, `popToRoot` | `UINavigationController` | A stack of screens in ztk, with `android.widget.Toolbar` (the action bar of the theme hidden) and the back gesture: `OnBackInvokedCallback` (`org.ztk.Back`) on Android 13 and later, the Back key before |
| Tabs | `TabScreen` with `-tabs` | `UITabBarController` | A bottom bar that ztk draws with a `LinearLayout` of `TextView`s, each with its icon over its title (the Material bottom bar is a library). The common SF Symbols map to icons of the framework |
| A list | `ListScreen` and `List` | `UITableView` with a data source | `ListView` with an adapter (RecyclerView is a library) |
| A row | the `cell` method | `UITableViewCell` | A row view of the adapter |
| Swipe actions on a row | the `actions` method | `UISwipeActionsConfiguration` | A row gesture in ztk (ItemTouchHelper is a library) |
| A button | `button` | `UIButton` with a configuration | `android.widget.Button` |
| A switch | `switch` | `UISwitch` | `android.widget.Switch` |
| A text field | `textfield` | `UITextField` | `android.widget.EditText` |
| A label | `label` | `UILabel` | `android.widget.TextView` |
| A slider | `slider` | `UISlider` | `android.widget.SeekBar` |
| A search field | `-search 1` on a list screen | `UISearchController` | `android.widget.SearchView` |
| An alert | `alert` | `UIAlertController`, style alert | `android.app.AlertDialog` |
| A sheet of actions | `actionsheet` | `UIAlertController`, style action sheet | `AlertDialog` with items |
| A sheet with a screen | `$screen present SCREEN -style sheet` | `UISheetPresentationController` | A dialog that ztk sizes as a sheet |
| A row of views | `stack` with `-axis` | `UIStackView` | `LinearLayout` |
| A Tk window in a screen | `tkview` | A `UIView` that ztk draws | A `SurfaceView` that ztk draws, through `SurfaceHolder.Callback` and `ANativeWindow_fromSurface` |

The Windows session checked the Android column in the emulator (Android 16) with `tests/android-dex.sh` of ztk#492. A native activity loads the classes of `classes.dex`, gives its window back to the views, and shows a `Button`, a `Switch`, a `ListView` with `org.ztk.Adapter`, and a `SurfaceView`. A tap on each view reaches native code, and native code draws in the `SurfaceView` among the views. With the theme that ztk had before (`Theme.NoTitleBar`), the views have the look of Android before Material, so an APK with the dex has `Theme.DeviceDefault.DayNight`. A Tk app looks the same with that theme: the surface of the activity covers the window. The theme has an action bar, which a native screen hides for its own `Toolbar`.

The views of the framework cover each row of the column. The views of Material 3 (a bottom bar, a floating action button, chips) and `RecyclerView` are libraries, which rule 7 keeps out ([android-first-class.md](android-first-class.md), decision 1).

## Layout

A screen lays out its views with one command: `stack`, a column or a row of views with spacing and alignment. It maps to `UIStackView` on iOS and to `LinearLayout` on Android, so each system does the layout, and the views follow the text size and the rotation with no script.

```tcl
set form [my add stack -axis vertical -spacing 12 -margins standard]
$form add [my label -text "Name"]
$form add [my textfield -placeholder "Ada" -content name]
$form add [my button -text "Save" -style filled -command [list [self] save]]
```

- `-margins standard` uses the layout margins of the system (`layoutMarginsGuide` on iOS, 16 dp on Android).
- A stack in a stack gives rows in a column.
- A list screen and a form screen need no layout code: the system lays out the rows.

A constraint API (Auto Layout) is out of scope for the first slice. A script that needs a free layout puts a Tk canvas or a Tk frame in the screen with `tkview`.

## Events

- A control has a `-command` option. The script runs with the object of the control appended, as `-command [list [self] changed]` calls `changed $sw`.
- A screen or a list has methods that ztk calls: `select`, `actions`, `move`, `delete`, `appear`, `disappear`, `search`. A method that the class does not define has a default.
- A screen also gets the virtual events of the app that Tk gives today: `<<AppBackground>>`, `<<AppForeground>>`, `<<MemoryWarning>>`, `<<Insets>>`.

## Native views and Tk together

| Case | How |
|---|---|
| A Tk canvas or a Tk frame inside a native screen | `my add tkview -window .chart`. ztk makes a toplevel for `.chart` that draws into a native view in place of the full screen. The native layout gives it its size, and `<Configure>` comes to `.chart`. |
| A whole Tk app as one screen | `TkScreen new .` puts the main window of Tk in a screen. A Tk app pushes native screens on top of it. |
| A native screen from a Tk app | `ztk::ios::app present SCREEN` shows a native screen over the Tk window, as a sheet or full screen. |

The focus, the keyboard, and the scroll:

- A tap on a Tk view makes it the first responder on iOS, and the keyboard of a Tk entry works as today. A tap on a native text field moves the first responder there, and the Tk focus goes to no widget.
- `tk insets` of a Tk view in a screen gives the parts of the view under the bars and the keyboard, from the safe area of that view.
- A native list scrolls itself. A Tk view inside a native scroll view gets no drag while the native view scrolls. A Tk view that scrolls (a text widget) is best a full screen or a fixed part of a stack.

## Threads

- On iOS each call from Tcl to UIKit is a direct call on the main thread. A callback of UIKit, such as a tap or a data source call, runs the method in the interpreter at once. A data source call during `reloadData` nests inside the Tcl command that called it, as a `-command` of Tk nests in `invoke`.
- On Android each call from Tcl goes to the main thread as a message, and the ztk thread waits for the result. A batch of calls (the build of a screen) goes as one message, so a screen costs one round trip. An event of a view goes to the ztk thread through the pipe of the backend and runs in the event loop of Tcl. A data source call (`getView` of the adapter) comes on the main thread at any time. So the adapter asks the ztk thread for the row and waits, with a limit of time.
- The rule for the script is the same on both: methods and `-command` scripts run in the interpreter thread, one at a time.

The Android details:

- **Calls to the views.** The ztk thread puts a batch of calls in a queue and writes one byte to `ui_pipe`, the pipe on the looper of the main thread that the soft keyboard uses today. The main thread runs the batch with its own `JNIEnv`, keeps the results, and wakes the ztk thread, which waits with a limit of 2 seconds. Past the limit the command fails with an error, and the script goes on.
- **Events of the views.** `Listener.fire` runs on the main thread. It copies what the event needs (the id, the code of the method, the number, and a text, since a Java object is a local reference of that call) into a command of the pipe of the backend, and returns at once. The ztk thread gives it to the core as a native event, and the `-command` runs in the event loop of Tcl. `fireZ`, for a method that returns a boolean (an editor action, a long click, a menu item), returns at once too: true when the view has a `-command` for it, so the main thread never waits for Tcl.
- **Rows of a list.** `Adapter.count` gives the count of the last `reload` of the script with no question: the adapter asks `sections`, `title`, and `rows` again only after a `reload`. `Adapter.view` reuses the view of a row that scrolled out (`convertView`) and asks the ztk thread for the content of the row. A question of the adapter waits up to 250 ms for the ztk thread to take it. Past it, the row shows empty, the next questions of the adapter fail at once, and the ztk thread reloads the list when it is free. A question that the ztk thread took waits for the answer, which runs in the limits of the script.
- **No deadlock.** While the ztk thread waits for a batch, it answers the requests for rows, so a `reloadData` in a batch, which makes the list ask for rows, finishes.
- **An ANR.** Android shows "isn't responding" when the main thread is busy for 5 seconds with an input event. The main thread waits for Tcl only for a row, up to 250 ms, so a slow script makes rows late and no ANR.

## Lists with many rows

- The data source is a set of methods: `sections`, `rows SECTION`, and `cell SECTION ROW CELL`. ztk asks only for the rows on the screen.
- ztk reuses the cells: `cell` gets a cell object that may have shown another row, and it sets each option that it uses.
- A row costs one method call and two or three `configure` calls. At about 1 µs for each row in all, a screen of 20 rows costs 20 µs, and a fast scroll of 120 rows in a second costs about 0.1 ms in a second.
- A cell object is made once and reused. A new TclOO object for each row costs 48 µs today (ztcl#894), so the design makes no object for each row.
- `$list reload`, `$list reloadRows ROWS`, `$list insertRows ROWS`, and `$list deleteRows ROWS` tell the native list about a change, with the animation of the system.
- The indent of an outline is the option `-indent LEVEL` of a cell (`indentationLevel` on iOS, padding on Android).

## Safe areas, dark mode, text size, accessibility, rotation

- **Safe areas.** A native screen keeps its content in the safe area with no script. A `tkview` gets the insets through `tk insets`.
- **Dark mode.** The native views use the dynamic colors of the system. A color option accepts a name of the system, such as `label`, `secondaryLabel`, `systemBackground`, `tint`, or a fixed color. The Tk views follow the dark mode as today.
- **Text size.** A text option accepts a text style, such as `-font body` or `-font headline`. The native view follows Dynamic Type or the font size of Android with no script. A fixed font size stays fixed.
- **Accessibility.** A native view has VoiceOver and TalkBack from its label. The script sets `-accessibilityLabel` on a control with no text, such as an icon button, and `-accessibilityHint` when the action is not clear from the label. A `tkview` has no accessibility tree on a phone until a phone backend of `src/a11y.zig` exists (work item 14).
- **Rotation.** The native layout follows the rotation. `-orientation` of `wm attributes` works as today for the app window.

## Lifetime and errors

| Case | Rule |
|---|---|
| `destroy` of a screen | ztk pops or dismisses the screen first, then frees its views, its child screens, and its native objects. |
| A native object freed by the system, such as a screen that the back gesture popped | ztk destroys the Tcl object after the animation ends. A method call on it after that gives the error `the screen was closed`. |
| A callback during `destroy` | ztk marks the object dead before it frees the native object. ztk drops a callback that arrives for a dead object. |
| A callback after the interpreter is deleted | Each native object holds a weak reference to the interpreter. After the delete, the native side drops each event. |
| An error in a method or a `-command` | It goes to `bgerror` as an error of a Tk binding does, with the class and the method in the error info. A data source method that fails gives an empty row, and the error goes to `bgerror`. |
| An error in a constructor | `new` gives the error, and ztk frees the native object. |

## Capabilities

The native commands reach no host resource by themselves: no file, socket, process, or environment. They show views, and they read what the user types. They follow rule 3 of ztcl: a script with no capability stays inside its interpreter. A later native API for the camera, the location, or the photo library is a capability of its own, with the permission text of the platform in `Info.plist` or the manifest.

## How the code reaches each system

### iOS: the Objective-C runtime

ztk calls UIKit through `objc_msgSend`, with no Objective-C or Swift source. Limits of this path:

- **Blocks.** An API with a block parameter needs a block object. ztk makes a block in Zig with the layout of the block ABI (an isa of `_NSConcreteGlobalBlock` or a heap block, a flags word, an invoke function, and a descriptor). The invoke function looks up the Tcl object and calls its method. This is work item 3.
- **Delegates and data sources.** ztk makes one class at run time for each protocol that it needs (`UITableViewDataSource`, `UITableViewDelegate`, `UISearchResultsUpdating`), with `class_addProtocol` and `class_addMethod`. Each method needs its type encoding, written by hand.
- **Subclasses.** ztk makes subclasses of `UIViewController` at run time for the methods that UIKit calls on a controller (`viewDidLoad`, `viewWillAppear:`).
- **Structs.** A method that returns a struct, such as `CGRect`, needs the `objc_msgSend` form of the struct. On arm64 the plain form returns it.
- **Swift-only APIs.** SwiftUI and the Swift-only parts of new APIs are out of reach.
- **Type checks.** `objc_msgSend` checks no type. A wrong signature crashes the app. So the low-level command has a fixed table of the methods that ztk calls, and a script cannot send any selector.

### Android: JNI and a small dex

A listener of a view is a Java interface. JNI cannot make a class that implements an interface with no Java code. So `ztk bundle` puts a small `classes.dex` in the APK (work item 4, ztk#492):

- `src/bundle/dex.zig` writes the dex format from class definitions in Zig, with no Android SDK and no Java on the build host.
- `org.ztk.Listener(long id)` implements the listeners of the framework that the native UI needs (a click, a long click, a checked change, a seek bar, a text watcher, an editor action, an item click, the clicks of a dialog, a query text, a menu item, `Runnable`, and `SurfaceHolder.Callback`). Each method calls the native `fire(id, what, object, number)` or `fireZ`, which `libztk.so` registers with `RegisterNatives`.
- `org.ztk.Adapter(long id)` extends `BaseAdapter`, an abstract class, for a `ListView`.
- `org.ztk.Back(long id)` implements `OnBackInvokedCallback` of Android 13 in a class of its own, so the other classes load on Android 10.

Two other ways were checked and dropped. `java.lang.reflect.Proxy` makes an object of an interface, but it needs an object of `InvocationHandler`, an interface too, and it makes no subclass of an abstract class such as `BaseAdapter`. A dex loaded from memory (`InMemoryDexClassLoader`) needs the same dex bytes, and a file in the APK is simpler.

The services of [android-first-class.md](android-first-class.md) add classes of the same kind: an `Activity` subclass for results and permissions, an `AccessibilityNodeProvider` for TalkBack, and an `InputConnection` for the input methods.

## Tests, and the desktop

- **On a desktop and in the headless build** the namespaces `ztk::ios` and `ztk::android` are absent. A script checks `ztk::platform os` (work item 9) or `namespace exists ztk::ios`.
- **In the Simulator** a test app runs a Tcl script inside the app with `ZTK_TEST_SCRIPT`. The script drives the native views with commands for tests: `$button tap`, `$list selectRow 0 3`, `$field type "hello"`, `$screen back`. It checks the state with `cget` and the output with `puts`. A shell script installs the app, starts it, and compares the output. This follows `tests/ios-sim.sh`.
- **Pictures** come from `xcrun simctl io booted screenshot` in light and dark, as in ztk#474.
- **The Android emulator** runs the same test scripts. A shell script bundles the test app with the script, installs it with `adb`, starts it, and compares the output in logcat, as `tests/android-life.sh` and `tests/android-dex.sh` do. The pictures come from `adb exec-out screencap -p`, with `cmd uimode night yes` for dark.
- **Each command** has its reference example, and the reference tool runs each example in the Simulator.

## The developer path

This section follows one developer who builds one app for a desktop and for phones. The desktop UI and the phone UIs differ on purpose. For each step it gives what exists, what is missing, and what is awkward.

### 1. Start a project

The recommended layout:

```
myapp/
  ztk.app            the project file: name, id, version, icons, targets
  main.tcl           picks the UI and starts it
  lib/               the model, storage, settings, and networking: no Tk
    model.tcl
    store.tcl
  ui/
    tk.tcl           the desktop UI with Tk widgets
    ios.tcl          the iOS UI with ztk::ios
    android.tcl      the Android UI with ztk::android
  actions.tcl        the actions: label, shortcut, icon, command
  msgs/              the strings of each language (msgcat)
  icons/             the icons at each density
  tests/             the tests of lib/, headless
```

- Exists: no command makes this layout.
- Missing: `ztk new NAME` writes this layout with a small working app (work item 10).

### 2. Keep logic apart from UI

The files of `lib/` use no Tk command. A UI file calls `lib/` and gets change notices through a small observer:

```tcl
# lib/model.tcl
namespace eval model {variable watchers {}}
proc model::watch {script} {variable watchers; lappend watchers $script}
proc model::Notify {what id} {
    variable watchers
    foreach w $watchers {after idle [list {*}$w $what $id]}
}
proc model::rename {id name} {
    variable names
    set names($id) $name
    Notify changed $id
}
```

- Exists: plain Tcl does this. `trace add variable` also works for one value.
- Missing: a page in the docs with this pattern and its rules (notices after idle, no Tk in `lib/`).

### 3. Write each UI

`ui/tk.tcl` uses Tk widgets, menus, and shortcuts. `ui/ios.tcl` uses `ztk::ios`, and `ui/android.tcl` uses `ztk::android`. Each file has its own design.

- Exists: Tk on each desktop, and Tk widgets by touch on phones.
- Missing: the native commands (this design).

### 4. Choose the UI at the start

```tcl
# main.tcl
set here [file dirname [info script]]
foreach f {lib/model.tcl lib/store.tcl actions.tcl} {source [file join $here $f]}
switch [ztk::platform os] {
    ios     {source [file join $here ui/ios.tcl]}
    android {source [file join $here ui/android.tcl]}
    default {source [file join $here ui/tk.tcl]}
}
ui::start [ztk::platform form]
```

- Exists: `tk windowingsystem` and `tk touchscreen`. Neither gives the platform or the form.
- `ztk::platform os` (`macos`, `windows`, `linux`, `ios`, `android`, `web`) and `ztk::platform form` (`desktop`, `phone`, `tablet`), work item 9, are done ([ztk::platform](../commands/platform.md)).

### 5. Share what is common

| Part | How |
|---|---|
| Strings and translations | `msgcat` with one file for each language in `msgs/`. Missing in ztk (work item 11). |
| Images and icons | One PNG for each density (`icon.png`, `icon@2x.png`, `icon@3x.png`). `image create photo -file` on a phone picks the density of the screen. Missing (work item 12). The native image option accepts a system symbol name (`-symbol trash`) or a Tk photo. |
| Colors and fonts | Names that work on each platform: `label`, `secondaryLabel`, `background`, `tint`, and the text styles `body`, `headline`, `caption`. On a desktop they map to the theme of ztk. Missing (work item 13). |
| Actions | One definition: `action define delete -label [mc Delete] -shortcut Mod1-BackSpace -symbol trash -command {ui::delete}`. The desktop UI makes menu entries and key bindings from it. A native UI makes a button, a swipe action, or a menu entry from it. Missing (work item 13). |

### 6. Run and debug each variant

| Variant | Command | State |
|---|---|---|
| Desktop | `ztk main.tcl` | Exists. |
| iOS Simulator | `ztk --ios main.tcl lib ui` | Exists. The output and the errors with file and line come to the terminal. |
| Android emulator | `ztk --android main.tcl lib ui` | Exists in the Windows session's work. |
| Reload | `ztk --ios --watch` | Missing. In the Simulator the app reads the files of the Mac, so a dev build sources the scripts from the project folder and restarts the UI on a change, with no install (work item 15). |

- Awkward: today the files of the app are a list of words after the script. The project file fixes this (step 8).

### 7. Test

- `lib/` runs headless in `ztcl` or `ztk --headless` with plain `tcltest` or the test form of the project.
- `ui/tk.tcl` runs in the headless backend of ztk, with pictures from `--screenshot`.
- `ui/ios.tcl` runs in the Simulator with `ZTK_TEST_SCRIPT`.
- `ui/android.tcl` runs in the emulator.

### 8. Bundle from one project file

`ztk bundle` with no file argument reads `ztk.app` in the current folder. The file is a Tcl dict, read with no command run:

```tcl
name    Outliner
id      org.beetlebug.outliner
version 0.2.0
icon    icons/app.png
main    main.tcl
files   {lib actions.tcl msgs icons}
targets {
    macos   {files {ui/tk.tcl}}
    windows {files {ui/tk.tcl}}
    linux   {files {ui/tk.tcl} desktop 1}
    ios     {files {ui/ios.tcl} devices {iphone ipad}}
    android {files {ui/android.tcl} permissions {}}
}
```

```sh
ztk bundle --target aarch64-ios -o Outliner.ipa
ztk bundle --target aarch64-linux-android -o Outliner.apk
ztk bundle --target x86_64-windows -o Outliner.exe
```

- Missing: the project file (work item 10), and the icon of an iOS app (`--icon` has no iOS form today).

### 9. Store and migrate user data

- `tk appdata` gives the folder of the app on a phone. On a desktop it gives an empty string, and the app picks its own folder. Awkward: a desktop app needs the same command. Work item 9 makes `tk appdata` give the folder of the platform on a desktop too (`~/Library/Application Support/NAME`, `%APPDATA%\NAME`, `$XDG_DATA_HOME/NAME`).
- A migration is plain Tcl: the data file has a version, and `lib/store.tcl` converts an old file at the start.

## The worked example: the outliner

[ztk-outliner](https://github.com/beetlebugorg/ztk-outliner) is the example app and the acceptance test of the native commands. It is an outliner of Markdown pages, a port of Logseq, with about 9,000 lines of Tcl.

### What it needs on each platform

| Platform | Needs |
|---|---|
| macOS | The menu bar of macOS with the standard menus, Command shortcuts, drag and drop of files and blocks, HiDPI, dark mode, a Dock menu with recent graphs, a signed app. |
| Windows | A menu bar in the window, Ctrl shortcuts, drag and drop, HiDPI, dark mode, a jump list with recent graphs, a signed program. |
| Linux | A menu bar, Ctrl shortcuts, drag and drop, HiDPI on Wayland, dark mode from the portal, a `.desktop` file. |
| iPhone | A navigation stack: the list of pages, then a page as a native list with an indent for each level. Swipe actions on a block (indent, outdent, delete). Drag to reorder. A tap on a block opens an edit screen with a text view and an accessory row over the keyboard (indent, outdent, link, task, done). Search in the list of pages. The journal of today as the first screen. |
| iPad | A split view: the list of pages on the left, the page on the right. A hardware keyboard with the desktop shortcuts. |
| Android phone and tablet | The same screens as iOS with the views of Android, and the back gesture. |

### The split of its code

The repo has this split already: `src/lib/` has 13 files and no Tk command, and `src/ui/` has 7 files with Tk. The work in the outliner repo, in order:

1. Move the change notices of `ol::graph` (the variable `listeners`) to a documented observer, and make `src/ui/` use only it.
2. Replace `ol::datadir` (which reads `env`) with `tk appdata` on a phone, since the app has no `env` capability.
3. Split `src/main.tcl` into the load of `lib/` and the choice of the UI with `ztk::platform`.
4. Move `src/ui/` to `ui/tk/` and add `ui/ios.tcl` and `ui/android.tcl` as the native commands come.
5. Add `ztk.app` when `ztk bundle` reads it.

### Its data on a phone

- The graph folder is in `tk appdata`, as `graphs/NAME/`. The index cache is in `tk appdata` too.
- Import: a zip of a graph folder from the Files app or the share sheet. Export: a zip of the graph folder to the share sheet. Both need a native API (work item 17).
- Speed: ztk-outliner#1 asks for one million blocks at 60 frames a second. On a phone, only the screen of rows is a native list, and the list asks for about 20 rows at a time, so the frame time does not grow with the graph. The open of the graph and the search index grow with the graph. The goal on an iPhone of 2024 or later: open with the cache under 1 s for 230,000 blocks, and a page with 10,000 blocks that scrolls at 60 frames a second.

### Before the native UI: the Tk outliner by touch

The Tk outliner runs on a phone today with `ztk --ios`. It needs finger scrolling (the Windows session builds it now) and a layout for a narrow window. The pictures of it on a phone and a tablet go in the platform docs. This work is in the outliner repo, in its own PRs.

## The first slice

The first slice is what the phone UI of the outliner needs, in this order:

1. `app root`, `Screen`, `NavigationStack` with `push` and `pop`, the title, and the back button.
2. `ListScreen` with sections, rows, `cell` with `-text`, `-detail`, `-indent`, `-accessory`, and `select`.
3. A row edit: `reloadRows`, `insertRows`, `deleteRows`.
4. Swipe actions (`actions`) and the alert for a delete (`alert`).
5. A text field and a text view, with an accessory row of buttons over the keyboard.
6. Search on a list screen.
7. Drag to reorder (`move`).
8. `button`, `switch`, and `stack` for the settings screen.
9. `TabScreen` (journals, pages, settings).
10. `tkview` for the graph view of the outliner.

An example app in `examples/native-ios.tcl` uses each part of the slice and looks as a settings app of iOS. A Simulator test keeps it running.

## The documentation plan

The docs are part of done for each command. A command with no reference entry and no example does not merge, and the reference tool fails on it.

1. **Reference entries.** Each class, command, option, method, and event has an entry in `docs/reference/`: one sentence of what it does, the synopsis, each parameter with its type and default, the return value, the errors, the platforms, and a short example that runs. A class page has a list of topics: creating, properties, methods, events, as in Apple's documentation. `tools/refdoc.tcl lint` checks the coverage of `ztk::ios` and `ztk::android` (work item 16).
2. **Task articles** in the platform sections of the docs: "Build your first native screen", "Navigate between screens", "Show a list", "Tabs", "Forms and text input", "Alerts and sheets", and "Mix native views and Tk". Each one starts from an empty file, ends with a working app, and has a picture after each step.
3. **One sample app** that the articles build up, in `examples/`, kept running by a Simulator test.
4. **A concept page** before the tasks: screens and views, the interpreter thread and the main thread, and the lifetime of an object.
5. **Pictures** of each component in light and dark from the Simulator and the emulator, with the names of `docs/site/shots/` (`ios-NAME-light.png`, `android-NAME-dark.png`).
6. **The writing** follows WRITING.md: short sentences, active voice, commands as commands, one term for one thing, and no status talk in a user page.

The Android pages use the same shape and the same article titles.

## Work items in order

1. ztk: the low-level command `ztk::ios::_view` with a fixed table of classes and selectors, and the TclOO module of the iOS classes.
2. ztk: run-time classes for the data source and the delegate of a table, and a subclass of `UIViewController`.
3. ztk: Objective-C blocks in Zig, for `UIAlertAction` and the swipe actions.
4. ztk (Windows session): the dex of listeners in the APK, and the call path to the main thread of Android.
5. ztk: the first slice on iOS, items 1 to 4, with reference entries and the first two articles.
6. ztk (Windows session): the same slice on Android.
7. ztk: items 5 to 10 of the slice on both platforms.
8. ztk: `examples/native-ios.tcl` and `examples/native-android.tcl`, with Simulator and emulator tests.
9. ztk: `ztk::platform os` and `ztk::platform form`, and `tk appdata` on a desktop.
10. ztk: the project file `ztk.app`, `ztk bundle` with no file argument, and `ztk new NAME`.
11. ztk: `msgcat`.
12. ztk: images at each density.
13. ztk: the shared names of colors, fonts, and actions.
14. ztk: an accessibility backend of `src/a11y.zig` for UIKit and for Android, for Tk views on a phone.
15. ztk: `ztk --ios --watch`.
16. ztk: the reference tool checks `ztk::ios` and `ztk::android`.
17. ztk: the share sheet and the document picker, for import and export.
18. ztcl#356: `callback`, `property`, and `classvariable`, and ztcl#894: a fast `destroy`.
19. ztk-outliner: the items of [The split of its code](#the-split-of-its-code), then its native phone UI.

## Open questions

- The name `ztk::platform`, or a subcommand of `tk`, such as `tk platform`.
- The format of the project file: a Tcl dict (this page) or another format.
- On iPad: a split view in the first slice, or after it.
