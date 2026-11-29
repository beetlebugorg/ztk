# On phones

ztk has backends for Android and iOS (issues #305 and #306). This page has the parts that a script sees on both: touch, the life of the app, the insets of the screen, the soft keyboard, and the size of text. The two backends give the same events, so one script runs on both. [On Android](android.md) and [On iOS](ios.md) go from a script to an app on each phone.

## Touch

The first finger on the screen is the pointer. It gives a `<Motion>` to its point and a press of button 1, then `<B1-Motion>` for each move, then a release of button 1 and a `<Leave>`. A button, a scrollbar, and each binding of button 1 work with no change. Each finger, the first one too, also gives its own events ([Each finger](#each-finger)). A gesture of the system, such as a swipe from the edge or a call, cancels a touch: the press ends with a release and a `<Leave>`, so a grab ends.

## The life of the app

The system can stop an app that is not in front. ztk sends these virtual events to `.`:

| Event | When |
|---|---|
| `<<AppBackground>>` | The app goes to the background. Save the state of the app here: the system can end the app after it with no other event. |
| `<<AppForeground>>` | The app comes back to the front. ztk draws each window again. |
| `<<LowMemory>>` | The system is short of memory. Drop the data that the app can make again. |
| `<<AppTerminate>>` | The app ends. |

```tcl
bind . <<AppBackground>> {save_state}
```

On Android, Back sends the app to the background as Home does, and the script goes on. The system can end the process of an app in the background with no event: the next launch runs the script from the start, so a script saves its state in `tk appdata` at `<<AppBackground>>`.

## Insets

A phone draws the app under its status bar, the bar of the home gesture, a notch, and the soft keyboard. `tk insets ?window?` gives the size of each part of a toplevel in logical pixels, and `<<Insets>>` comes to the toplevel at each change:

```tcl
bind . <<Insets>> {
    set i [tk insets .]
    pack configure .main -padx [dict get $i left] \
        -pady [list [dict get $i top] [expr {max([dict get $i bottom], [dict get $i keyboard])}]]
}
```

`tk insets` gives a dict with `top`, `left`, `bottom`, `right`, and `keyboard`, the height of the part of the window under the soft keyboard. On a desktop each value is 0.

## The soft keyboard

The soft keyboard opens at a focus in the entry, the spinbox, the combobox, or the text widget, and types into it.

- On iOS, the keyboard types its text into the widget, its Delete key is BackSpace, and Return is the key Return. The marked text of an input method (Chinese, Japanese, Korean), a swipe, and the corrections of the keyboard do not work yet ([On iOS](ios.md#not-yet)).
- On Android, the keyboard sends key events: letters, digits, BackSpace, and Enter. A composition (Chinese, Japanese, Korean), a swipe, and a correction do not work yet ([On Android](android.md#not-yet)).

## The size of text

The size of text that the user chose in the settings of the system (the font scale of Android, Dynamic Type of iOS) scales the text of the styles, the sizes in px and pt of a style sheet too, and the named fonts, such as `TkDefaultFont` and a font of `font create` with a size. A size in a `-font` value, such as `-font {Helvetica 12}`, stays as it is. A change of the size of text while the app runs comes to the app at once.

## Each finger

Each finger on the screen gives virtual events to the widget where it began: `<<TouchBegan>>`, `<<TouchMoved>>`, and `<<TouchEnded>>` (also for a cancel), with `%x` and `%y` in that widget and `%d` the number of the finger. The first finger gives them beside its pointer events, so two fingers can hold two buttons:

```tcl
bind .pad <<TouchBegan>> {press %d %x %y}
bind .pad <<TouchEnded>> {release %d}
```

## The screen

- `tk touchscreen` gives 1 on a phone, else 0.
- `wm attributes . -orientation landscape` keeps the screen in landscape; `portrait` and `any` (the default) are the other values. A desktop keeps the value, with no effect.
- `wm attributes . -zoom 1.5` makes the content of the window larger: the window keeps its pixels, and its size in logical pixels divides by the factor (0.25 to 8). A desktop keeps the value, with no effect.
- `tk appdata` gives a writable folder for the data of the app, which the file commands reach, or an empty string on a desktop.

## An example: the games of the Toys page

The games of the [Toys](toys.md) page run on a phone with no change, through a host written only with the commands of this page: `docs/toys/native/toyhost.tcl`. An app of a game is the game script and the host, with a main script of two lines that sources both (`docs/toys/native/NAME.tcl`):

```sh
ztk bundle -o Lamplighter.apk --target aarch64-linux-android \
    docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl docs/toys/native/toyhost.tcl
```

The same files make the app for iOS, and `ztk --ios` runs it in the iOS Simulator:

```sh
ztk --ios docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl docs/toys/native/toyhost.tcl
ztk bundle -o Lamplighter.app --target aarch64-ios-simulator \
    docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl docs/toys/native/toyhost.tcl
```

The host gives the game the keys of the site. With `tk touchscreen`, it sets the orientation that the game gives with `-orientation`, and makes the game fill the screen with `-zoom` inside `tk insets`. Each game reads taps, swipes, and drags on its own canvas with the pointer bindings of Tk ([Touch](toys.md#touch)), so the host shows no buttons. For a game that does not read touch, the host places a d-pad, A, B, and Start in the margins beside the game, where each finger holds its own button through `<<TouchBegan>>` and `<<TouchEnded>>`. The game keeps its saved state in `toy.save` of `tk appdata`.
