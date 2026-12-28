# Touch and the screen

A Tk script runs as an app on an Android or iOS phone or tablet. The app fills the screen, and the widgets of Tk and ttk work by touch. The same script runs on a desktop with `ztk main.tcl`, so you can write and try it there first.

This page has the parts that are the same on Android and on iOS: touch, the soft keyboard, the screen, the life of the app, and the saved data. The [Android](android/README.md) and [iOS](ios/README.md) sections show how to build and run the app on each platform.

## Touch

A touch screen of a desktop works the same way: on Windows (`WM_POINTER`, #2416) and on Linux with Wayland or X11, each finger gives the events of this section, and a mouse keeps the events of a mouse.

The first finger on the screen is the pointer. A finger down is a press of button 1, a move is `<B1-Motion>`, and a finger up is a release of button 1. So a binding for the mouse works for a finger with no change:

- A tap is a click. A tap on a button, a check button, a radio button, or a tab of a notebook invokes it.
- A tap on a row of a listbox or a treeview selects the row.
- A tap on a menubutton or a combobox opens its menu or its list. A tap on an entry of the menu or the list picks it. On a phone the list of a combobox is a sheet on the bottom edge of the screen, with the rest of the window dimmed; a tap on the dimmed part closes it with no change. When the sheet would cover the combobox, the window moves up with it, so the combobox stays in view above the sheet.
- A tap on an option menu of `tk_optionMenu` opens it over its button, with the current value under the finger. A tap on an entry picks it. A slide of the finger to an entry and a lift there picks it too.
- A drag that begins on an entry, a spinbox, or a combobox scrolls the view around it, and the field takes no focus, so no keyboard opens. A drag across a field whose text is longer than the field moves the text. With nothing to scroll, the drag does nothing. A tap gives the field the focus and places the cursor. A long press and the handles select text (see below). With `set ::ztk::magnifier 0`, a drag in such a field selects text, as a drag of the mouse does.
- A drag of the thumb of a scrollbar scrolls the view. The modern theme shows the thumb while the view scrolls and while the pointer is over the scrollbar, so the thumb shows when a finger touches the scrollbar.
- A drag on a canvas with no `-scrollregion` gives `<B1-Motion>` to the bindings of the canvas and of its items.

### Scroll with a finger

A drag in a text widget, a listbox, a treeview, or a canvas with a `-scrollregion` scrolls its view, as on the other apps of a phone. The content moves with the finger, and after a fast lift it glides on and slows down. A touch on a view that glides stops it, and that touch is no click. A drag on a widget inside a view that scrolls, such as a button in a text widget, scrolls the view too. When views are inside each other, the drag moves the first one that scrolls the way the finger goes: a drag down that begins on a list that only scrolls across moves the page around the list.

On these views the press of button 1 waits for the finger:

- A lift before a move of 10 pixels is a tap: the press and the release of button 1 come at the lift. A tap selects a row or puts the insert cursor in the text.
- A finger that stays for half a second without a move presses button 1 then, as a mouse does. A drag after it selects text or rows.

A drag keeps the meaning that it has with a mouse on a scrollbar, a scale, a menubutton, and a paned window. It keeps it also on a widget with a binding of its own for `<B1-Motion>`, `<<TouchBegan>>`, or `<<TouchMoved>>`, and on an item of a canvas with a binding for a press or a drag of button 1. So a game that reads the finger on its canvas gets each event at once:

```tcl
canvas .c -scrollregion {0 0 400 2000} -yscrollcommand {.s set}
scrollbar .s -command {.c yview}
pack .s -side right -fill y
pack .c -side left -fill both -expand 1
.c create rectangle 20 20 120 80 -fill orange -tags knob
# A drag on the knob moves it; a drag elsewhere scrolls the canvas.
.c bind knob <B1-Motion> {.c coords knob \
    [expr {[.c canvasx %x]-50}] [expr {[.c canvasy %y]-30}] \
    [expr {[.c canvasx %x]+50}] [expr {[.c canvasy %y]+30}]}
```

A gesture of the system, such as a swipe from the edge of the screen or a call, cancels a touch. The press then ends with a release and a `<Leave>`, so a grab and the press of a button end.

### A long press

A finger that stays for half a second, with a move of less than 10 pixels, is a long press. On a widget with a binding of a press of button 3, in one of its tags, a long press is a press of button 3 at the point of the finger, and the lift is its release. So the context menu of a desktop app opens on a phone with no change:

```tcl
text .t
pack .t -fill both -expand 1
menu .m -tearoff 0
.m add command -label Copy -command {tk_textCopy .t}
.m add command -label Paste -command {tk_textPaste .t}
bind .t <Button-3> {tk_popup .m %X %Y}
```

The menu of `tk_popup` opens under the finger, and stays open when the finger lifts there. A tap on an entry picks it, and a tap out of the menu closes it. On such a widget a tap waits for the lift, as on a view that scrolls.

On a widget with no binding of button 3, a long press presses button 1 at the point of the finger, so a drag after it selects text or rows.

### The magnifier

On an `entry`, a `ttk::entry`, a `spinbox`, a `ttk::spinbox`, a `ttk::combobox`, or a `text`, a long press shows a magnifier above the finger: the text under the finger at two times its size, with the insertion cursor. A drag moves the insertion cursor with the finger, and the magnifier follows. The lift leaves the cursor there, with the focus on the widget and no selection. Near the top of the window the magnifier shows below the finger. A tap on these widgets waits for the lift, and a drag before the long press selects, as before.

![A phone form with an entry: a long press on the word "tent" shows a rounded box above the finger with the text "the tent a" at two times its size and the insertion cursor in the word](../site/shots/magnifier-entry-light.png)

![The same magnifier in the dark scheme](../site/shots/magnifier-entry-dark.png)

At a scale of 1, as on a touch panel of 800 by 480, the magnifier keeps its size in logical pixels and its text stays sharp:

![The same form at a scale of 1: the magnifier above the finger shows "the tent a" at two times its size](../site/shots/magnifier-entry-light-1x.png)

![The magnifier at a scale of 1 in the dark scheme](../site/shots/magnifier-entry-dark-1x.png)

A drag in a `text` moves the cursor along the line, and the magnifier follows the finger:

![A text of three lines: the finger has moved the insertion cursor into the word "and", and the magnifier above it shows "and clim" at two times its size](../site/shots/magnifier-text-light.png)

![The same drag in the dark scheme](../site/shots/magnifier-text-dark.png)

Near the top of the window the magnifier shows below the finger:

![An entry at the top of the window: the magnifier with "the tent" shows below the finger, over the text widget](../site/shots/magnifier-top-light.png)

One long press, a drag, and the lift:

![An animation: a finger presses the entry, the magnifier appears, the cursor moves to the right with the finger, and the magnifier goes at the lift](../site/shots/magnifier-drag-light.png)

Only a finger shows it: the mouse and the pen keep their behavior. Set the variable `::ztk::magnifier` to 0 to turn it off, and a long press then presses button 1:

```tcl
set ::ztk::magnifier 0
```

A widget with a binding of a press of button 3 keeps its menu: the long press opens the menu.

After a finger leaves one of these widgets, its selection shows a handle at each end: a bar and a round knob below it, in the color of the focus border. A finger on a knob drags that end of the selection, with the magnifier at once and no long press, and the other end stays. The handles hide while the widget has no selection, and go when it loses the focus. `set ::ztk::magnifier 0` turns them off too.

![A text with the words "trail starts at the" selected: a bar and a round knob mark each end of the selection](../site/shots/magnifier-handles-light.png)

![The same handles in the dark scheme](../site/shots/magnifier-handles-dark.png)

The pictures come from `zig-out/bin/ztk --headless --scale 2 --allow file,channels,event tools/magnifier-shots.tcl`, with `ztk::snapshot` and the touches of `ztk::inject`.

### Each finger

Each finger, the first one too, also gives virtual events to the widget where it went down:

| Event | When |
|---|---|
| `<<TouchBegan>>` | The finger goes down. |
| `<<TouchMoved>>` | The finger moves. |
| `<<TouchEnded>>` | The finger goes up, or the system cancels the touch. |

`%x` and `%y` are the point of the finger in that widget, `%d` is the number of the finger, and `%t` is the time of the event in milliseconds. The widget keeps the events of a finger when the finger moves out of it. When the widget is destroyed, the nearest widget above it gets the rest of the events. Use these events for two or more fingers at a time, for example for two buttons of a game. This canvas draws a dot under each finger:

```tcl
canvas .pad -width 300 -height 200 -background white
pack .pad
bind .pad <<TouchBegan>> {
    .pad create oval [expr {%x-15}] [expr {%y-15}] \
        [expr {%x+15}] [expr {%y+15}] -fill blue -tags f%d
}
bind .pad <<TouchMoved>> {.pad moveto f%d [expr {%x-15}] [expr {%y-15}]}
bind .pad <<TouchEnded>> {.pad delete f%d}
```

### Two fingers

Two fingers on the screen give a pinch to the widget under the first finger:

| Event | When |
|---|---|
| `<<PinchBegan>>` | The second finger goes down. |
| `<<PinchMoved>>` | One of the two fingers moves. |
| `<<PinchEnded>>` | One of the two fingers goes up. |

`%x` and `%y` are the point between the two fingers in that widget, and `%d` is the distance of the fingers over their distance at `<<PinchBegan>>`: 1.0 at the start, 2.0 when the fingers are twice as far apart, and 0.5 at half the distance. A third finger has no part in the pinch. This canvas zooms its items about the point between the fingers:

```tcl
canvas .c -width 300 -height 300 -background white
pack .c -fill both -expand 1
.c create rectangle 100 100 200 200 -fill orange
bind .c <<PinchBegan>> {set ::last 1.0}
bind .c <<PinchMoved>> {
    .c scale all %x %y [expr {%d / $::last}] [expr {%d / $::last}]
    set ::last %d
}
```

On a widget with a binding for one of these events, a second finger ends the scroll of a view and the wait of a tap: the first finger gives no more click. When one of the two fingers lifts, the pinch ends, and the finger that is left scrolls the view again from where the view is. It gives no click.

On each other widget a second finger ends nothing. A scroll, a drag, the magnifier, and a held menu go on with the first finger, so a thumb that rests on the screen is no trouble. When the first finger is still a tap, on a widget with no binding for a drag, a press, or a release, the tap ends at once and the new finger is the first one. So two thumbs tap two buttons one after the other with no lift between, as on a calculator, and each button acts in the order of the presses. The on-screen keyboard types the same way: the key of the first thumb is typed when the second thumb comes down.

**Each finger can scroll a view of its own.** While the first finger is on the content of a view, a finger that comes down on the content of another view scrolls that view, and the lift glides it on. Such a finger gives no press and no tap, so a second finger that only touches the other view selects nothing there. A finger that comes down on the view of the first finger rests: the view follows the first finger alone, and does not jump. When the first finger lifts, the finger that rests scrolls the same view on from where it is, with no glide between. When the first finger is still and the second one drags, the second one scrolls the view and the first one rests, so neither is a tap. A view has one finger at a time: a finger that comes to a view that another finger scrolls already, also by way of a view inside of it, moves nothing.

**Each finger can hold a control of its own.** While the first finger goes on with its work, a finger that comes down on another control is the press of button 1 for that control, until the finger ends. The control gets `<Enter>`, `<ButtonPress-1>`, `<B1-Motion>`, `<ButtonRelease-1>`, and `<Leave>` of that finger, with its place in `%x` and `%y`, so two fingers move two scales, or hold two buttons that have a binding for the press. Up to nine such fingers hold nine controls. `winfo pointerxy` stays the place of the first finger. Such a finger holds no text field, no control that a finger has already, and nothing while a menu is posted, and it scrolls no view. While the first finger scrolls a view, a finger on a control in that view presses nothing, as the control moves under it: a hand can rest there. A control beside the view can be held.

The pinch of a trackpad gives the same three events, to the widget under the pointer at `<<PinchBegan>>` (#2422), so one binding zooms on each device. `%d` is the scale since `<<PinchBegan>>`, and `%x` `%y` the point of the pointer.

| Platform | Source | Begin and end | Scale |
|---|---|---|---|
| Windows | A precision touchpad: `WM_MOUSEWHEEL` with `MK_CONTROL`, and a step that is no whole step of 120 or no Ctrl key down | The first step; 150 ms with no step | The product of `exp(delta / 360)` of each step: 360 is the K of 300 of a browser, in the units of Windows (120 for each 100 of a browser) |
| Windows | A touch screen: two fingers of `WM_POINTER`, as on a phone | The second finger goes down; a finger goes up | The distance of the fingers over the distance at the start |
| Linux, Wayland | `zwp_pointer_gestures_v1`: the pinch of the pointer, where the compositor has it | `begin`, `end` (a cancelled end is an end) | The `scale` of each `update`, which is the scale since `begin` |
| macOS | A trackpad: `magnifyWithEvent:` | The phase of the event | The product of 1 + `magnification` of each step |
| A browser | Chrome and Firefox: a `wheel` with `ctrlKey` | The first step; 150 ms with no step | The product of `exp(-deltaY / 300)` of each step |
| A browser | Safari: `gesturestart`, `gesturechange`, `gestureend` | `gesturestart`, `gestureend` | `scale` of the event |

## The soft keyboard

The soft keyboard opens when an entry, a spinbox, a combobox, or a text widget gets the focus. A tap on one of these widgets gives it the focus. The keyboard closes when the focus goes to a widget of another kind, so `focus .` closes it:

```tcl
ttk::entry .e
pack .e -padx 20 -pady 20
bind .e <Return> {focus .}
```

When the keyboard covers the widget with the focus, the widgets of the window move up so that the widget shows above the keyboard, and they move back down when the keyboard closes. A tap hits the widget where it shows. The layout does not change, so a script needs no binding for the keyboard; `keyboard` of `tk insets` gives its height.

The keys of the keyboard go to the widget as key events, so the bindings of `<Return>`, `<BackSpace>`, and `<KeyPress>` work. The text that each keyboard types is on [On Android](android/widgets.md#the-soft-keyboard) and [On iOS](ios/widgets.md#the-soft-keyboard).

## The language of the phone

A script shows its texts in a language of its choice with msgcat: [Translations](../i18n.md). msgcat reads its first locale from the environment, so a phone app sets the locale with `msgcat::mclocale`, for example from a choice of the user.

## The screen

The window `.` fills the screen. Sizes are in logical pixels: a point on iOS, and a density-independent pixel (dp) on Android. `winfo width .` and `winfo height .` give the size of the screen in logical pixels. `<Configure>` comes to `.` at each change of the size, such as a turn of the phone.

| Command | Description |
|---|---|
| `tk touchscreen` | Gives 1 on a phone or a tablet, and 0 on a desktop. |
| `wm attributes . -orientation landscape` | Keeps the screen in landscape. The values are `any` (the default), `landscape`, and `portrait`. |
| `wm attributes . -zoom 1.5` | Makes the content of the window larger. The window keeps its pixels, and its size in logical pixels divides by the factor. The factor is from 0.25 to 8. |
| `tk insets ?window?` | Gives the parts of a toplevel under the bars of the system and the soft keyboard. |

A desktop keeps the values of `-orientation` and `-zoom` with no effect, so one script runs on both. A web page zooms its window as a phone does ([The zoom of the window](../web.md#the-zoom-of-the-window)).

```tcl
if {[tk touchscreen]} {
    wm attributes . -orientation landscape
    wm attributes . -zoom 1.5
}
```

To test the phone path of a script on a desktop, run it headless with a touch screen and the size of a phone. `tk touchscreen` gives 1, `winfo screenwidth` and `winfo screenheight` give the size, and the window of `.` starts at that size:

```sh
ztk --headless --touch --size 390x844 app.tcl
```

### Insets

A phone draws the app under its status bar, the bar of the home gesture, a notch or a cutout, and the soft keyboard. `tk insets` gives a dict with `top`, `left`, `bottom`, `right`, and `keyboard`, in logical pixels. `keyboard` is the height of the part of the window under the soft keyboard. `<<Insets>>` comes to the toplevel at each change. On a desktop each value is 0.

With a menu bar of `-menu`, the core already places the bar and the widgets below the top inset, so do not also pad the top by `tk insets`; a toplevel with no menu bar is not moved.

This form keeps its widgets inside the insets and above the keyboard:

```tcl
ttk::frame .main -padding 12
ttk::label .main.l -text "Name"
ttk::entry .main.e
ttk::button .main.ok -text "Save" -command {focus .}
pack .main.l .main.e .main.ok -fill x -pady 6
pack .main -fill both -expand 1
bind .main.e <Return> {focus .}
bind . <<Insets>> {
    set i [tk insets .]
    set bottom [expr {max([dict get $i bottom], [dict get $i keyboard])}]
    pack configure .main -padx [list [dict get $i left] [dict get $i right]] \
        -pady [list [dict get $i top] $bottom]
}
```

### The size of text

The size of text in the settings of the system (the font size of Android, Dynamic Type of iOS) scales these fonts:

- The named fonts, such as `TkDefaultFont`, and a font of `font create` with a size.
- The text of the styles, and the sizes in px and pt of a style sheet ([Styling](../styling.md)).

A size in a `-font` value, such as `-font {Helvetica 12}`, stays as it is. Use the named fonts for text that must follow the setting. A change of the setting while the app runs goes to the app at once.

### Dark mode

The colors of the themes follow the light or dark mode of the system, also when it changes while the app runs. `ztk::style scheme` gives `light` or `dark`. A rule of a style sheet in `@media (prefers-color-scheme: dark)` gives the colors of the dark scheme ([Styling](../styling.md)).

At a change of the mode, `.` gets `<<SchemeChanged>>`, after the themes have their new colors. A script that draws with colors of its own, such as the items of a canvas, draws them again there:

```tcl
proc paint {} {
    set ink [expr {[ztk::style scheme] eq "dark" ? "#e8e8ec" : "#202024"}]
    .c itemconfigure label -fill $ink
}
bind . <<SchemeChanged>> paint
```

## The life of the app

The system can stop an app that is not in front. ztk sends these virtual events to `.`:

| Event | When |
|---|---|
| `<<AppBackground>>` | The app goes to the background. In the background the app draws no frame. |
| `<<AppForeground>>` | The app comes back to the front. ztk draws each window again. |
| `<<LowMemory>>` | The system is short of memory. Drop the data that the app can make again. |
| `<<AppTerminate>>` | iOS ends the app while it runs. Android does not send this event. |

The system can end the process of an app in the background with no event. The next launch then runs the script from the start. So save the state of the app at `<<AppBackground>>`, and read it at the start.

### Where to save

`tk appdata` gives a writable folder of the app, as the file commands name it. On a phone, in an app of `ztk bundle`, that folder is the root folder of the file commands, so `tk appdata` gives `/`. On a desktop it gives the data folder of the user with the name of the app, with no extension: `$XDG_DATA_HOME/NAME` or `~/.local/share/NAME` on Linux, `~/Library/Application Support/NAME` on macOS, and `%APPDATA%\NAME` on Windows. It needs no capability `env`. The folder may not exist yet, so the app makes it with `file mkdir`. With no `HOME` (or no `APPDATA` on Windows), it gives an empty string. On a phone, the app copies its files from `ztk bundle` into this folder at each start. So save data in a file with a name of its own, and not in a file of the app. `game save` writes to `game-saves` of this folder on a phone. On a desktop it uses the folder of each platform for the data of a game, which on Windows is Saved Games ([Games: the loop and actions](../game-loop.md#saves)).

```tcl
set ::count 0
proc statefile {} {
    set dir [tk appdata]
    if {$dir eq ""} {return count.txt}
    file mkdir $dir
    return [file join $dir count.txt]
}
if {[file exists [statefile]]} {
    set f [open [statefile]]
    set ::count [read -nonewline $f]
    close $f
}
proc save_state {} {
    set f [open [statefile] w]
    puts $f $::count
    close $f
}
ttk::button .b -textvariable ::count -command {incr ::count}
pack .b -padx 40 -pady 40
bind . <<AppBackground>> save_state
```

These commands need the `file` and `channels` capabilities. An app of `ztk bundle` has them by default.

## Open a link or a file in the app

An app can own a URL scheme, such as `cards:` for the links `cards://...`, and file extensions, such as `.cards`. A tap on such a link, or on such a file in another app, opens the app and gives it the URL or the file. Give each one to `ztk bundle`, with one flag for each:

```sh
ztk bundle -o Cards.apk --target aarch64-linux-android --url-scheme cards --file-type cards main.tcl
ztk bundle -o Cards.app --target aarch64-ios-simulator --url-scheme cards --file-type cards main.tcl
```

ztk sends a virtual event to `.`, with the URL or the path in `%d`:

| Event | `%d` |
|---|---|
| `<<OpenURL>>` | The URL, such as `cards://card/42`. |
| `<<OpenFile>>` | The path of the file for the file commands, such as `/ztk-opened/deck.cards`. |

```tcl
bind . <<OpenURL>> {show_link %d}
bind . <<OpenFile>> {import_deck %d}
```

The event comes when the app runs, and when the link or the file starts the app: then it comes after the script has run, at the first `update` or in the event loop, so a binding of the main script gets it.

- A scheme has lowercase letters, digits, `+`, `-`, and `.`, from a letter. A file type is an extension with no dot.
- The file commands of an app of `ztk bundle` stay in the folder of the app, and the file comes from another app. So ztk copies the file to the folder `/ztk-opened` of the app, with its name, and the path names that copy. A copy replaces the last file of the same name. A desktop run with no root folder (`ztk main.tcl`) gets the path of the file itself.
- On Android the name is the name that the content provider gives. The app owns the type of an extension that Android knows, such as `pdf`. For another extension the filter is the type `application/octet-stream`, which a file manager gives to a file of an unknown kind.
- On macOS a script of Tk can define `::tk::mac::LaunchURL` and `::tk::mac::OpenDocument`, as Tk for macOS has them. ztk calls the one that the script has, then sends the event.

`ztk::inject . url URL` and `ztk::inject . file PATH` send the same events in a test, with no system.

## An example: the games of the Toys page

The games of the [Games](../toys.md) page run on a phone with no change, through a host written only with the commands of this page: `docs/toys/native/toyhost.tcl`. An app of a game is the game script and the host, with a main script of two lines that sources both (`docs/toys/native/NAME.tcl`):

```sh
ztk bundle -o Lamplighter.apk --target aarch64-linux-android \
    docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl \
    docs/toys/native/toyhost.tcl
ztk --ios docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl \
    docs/toys/native/toyhost.tcl
```

No game has a d-pad: each one reads the finger on its canvas. Lamplighter and Tin Moon keep the screen in landscape, and Skate Pond turns with the phone. [iOS features](ios/features.md#the-games-of-the-toys-page) and [Android features](android/features.md#the-games-of-the-toys-page) show the games on each phone.

On a touch screen, the host sets the orientation of the game with `-orientation`, and makes the game fill the screen with `-zoom` inside `tk insets`. Each game reads taps, swipes, and drags on its own canvas with the pointer bindings of Tk ([Touch](../toys.md#touch)). For a game that does not read touch, the host puts a d-pad, A, B, and Start in the margins beside the game. Each finger holds its own button through `<<TouchBegan>>` and `<<TouchEnded>>`. The game keeps its saved state in `toy.save` in `tk appdata`.

## Limits

- A finger gives no button 2. Button 3 comes only from a long press ([A long press](#a-long-press)).
- ztk has no zoom of its own for a pinch: a script zooms with the pinch events ([Two fingers](#two-fingers)).
- On iOS and Android, the composition of an input method (Chinese, Japanese, and Korean), a word from a swipe on the keyboard, and the corrections of the keyboard go to the widget: the keyboard reads the text around the insert cursor of the widget, and edits it with the keys BackSpace, Left, and Right and with typed text, so the bindings of the widget run. On Android this needs the `classes.dex` that `ztk bundle` writes; an APK with no dex gets key events only.
- Native APIs of the phone, such as the location and the sensors, are not available yet.
