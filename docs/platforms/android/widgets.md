# Widgets on Android

The widgets of Tk and ttk work by touch on Android with no change to a script. This page shows the soft keyboard, the screen, and the Back gesture. [Touch and the screen](../phones.md) has the touch events, the insets, and the size of text, which Android and iOS share. For the native views of Android, such as lists, tabs, and text fields, see [Native screens and controls](README.md#native-screens-and-controls).

## Touch

A tap is a click: it invokes a button, toggles a check button, selects a row, and opens a menu. A drag in a text widget, a listbox, a treeview, or a canvas with a `-scrollregion` scrolls its view, and the view glides on after a fast lift. A long press is button 3, and two fingers give the pinch events ([Touch](../phones.md#touch)).

<!-- figure: android-gallery-tree | The gallery on Android with the tab Tree open: a treeview of folders and files with their sizes | The tab Tree of the gallery: `tab=tree` in `gallery.state`. -->

<!-- figure: android-gallery-canvas | The gallery on Android with the tab Canvas open: a bar chart of five colored bars | The tab Canvas: `tab=canvas` in `gallery.state`. -->

The theme follows the light and the dark mode of Android while the app runs. `adb shell cmd uimode night yes` turns on the dark mode of the emulator.

<!-- figure: android-gallery-dark | The widget gallery on an Android phone in the dark mode | The gallery in the dark mode of Android. -->

## The soft keyboard

The keyboard opens when an entry, a spinbox, a combobox, or a text widget gets the focus, and it closes when the focus goes to a widget of another kind. It types its text into the widget, also accented letters, the letters of other scripts, the composition of an input method (Chinese, Japanese, Korean), a word from a swipe, and its corrections. Backspace is the key `BackSpace`, and Enter is the key `Return`.

A hardware keyboard, such as the keyboard of the emulator, gives key events: the Latin letters, the digits, the space, the comma, the period, Backspace, Enter, Tab, Escape, Delete, Home, End, and the arrows.

```tcl
ttk::entry .e
pack .e -padx 20 -pady 20
bind .e <Return> {focus .}
```

<!-- figure: android-gallery-keyboard | The gallery on Android with the soft keyboard open under the entry | The soft keyboard of Android. The gallery keeps its widgets above it with `tk insets`. -->

## The screen

The window `.` fills the screen in the four orientations. Sizes are in density-independent pixels (dp). `tk insets` has the status bar, the bar of the gesture, the cutout of the camera, and the soft keyboard.

The app draws under the status bar and the bar of the gesture. Their icons follow the background of `.`: dark icons over a light background, and light icons over a dark one.

```tcl
wm attributes . -orientation landscape
```

<!-- figure: android-gallery-landscape | The gallery on an Android phone in landscape, with its two groups of widgets side by side | The gallery in landscape. -->

The font size of Android scales the named fonts, such as `TkDefaultFont` ([The size of text](../phones.md#the-size-of-text)). The text is in the fonts of ztk: Inter and JetBrains Mono.

<!-- figure: android-gallery-tablet | The gallery on an Android tablet in portrait, in two columns | The gallery on a tablet of 800 by 1280 dp. The emulator of a phone takes that size with `adb shell wm size 1600x2560` and `adb shell wm density 320`. -->

## Back

The Back key and the back gesture go to the system. They send the app to the background as Home does, and the script goes on.

The next launch shows the app as it was. `exit` ends the app.

The next page, [Menus](menus.md), shows the menus on Android.
