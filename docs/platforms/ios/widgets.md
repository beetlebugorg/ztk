# Widgets on iOS

The widgets of Tk and ttk work by touch on iOS with no change to a script. This page shows the soft keyboard, the screen in both orientations, and the iPad. [Touch and the screen](../phones.md) has the touch events, the insets, and the size of text, which iOS and Android share.

## Touch

A tap is a click: it invokes a button, toggles a check button, selects a row, and opens a menu. A drag in a text widget, a listbox, a treeview, or a canvas with a `-scrollregion` scrolls its view, and the view glides on after a fast lift. A long press is button 3, and two fingers give the pinch events ([Touch](../phones.md#touch)).

<!-- figure: ios-gallery-tree | The gallery on an iPhone with the tab Tree open: a treeview with the folders Documents and Pictures | The tab Tree of the gallery on an iPhone. -->

<!-- figure: ios-gallery-canvas | The gallery on an iPhone with the tab Canvas open: a bar chart of five colored bars | The tab Canvas of the gallery on an iPhone. -->

<!-- figure: ios-gallery-dark | The widget gallery on an iPhone in the dark mode of iOS | The gallery in the dark mode of iOS. The theme follows the mode of the system while the app runs. -->

## The soft keyboard

The keyboard opens when an entry, a spinbox, a combobox, or a text widget gets the focus, and it closes when the focus goes to a widget of another kind. It types its text into the widget, also accented letters, the letters of other scripts, the composition of an input method (Chinese, Japanese, Korean), a word from a swipe, and its corrections. Its Delete key is the key `BackSpace`, and Return is the key `Return`.

```tcl
ttk::entry .e
pack .e -padx 20 -pady 20
bind .e <Return> {focus .}
```

<!-- figure: ios-gallery-keyboard | The gallery after a tap on its entry: the entry has the focus, and the keyboard of iOS covers the lower part of the screen | The keyboard of iOS. The gallery moves its bottom edge above the keyboard with the `keyboard` value of `tk insets`. -->

## The screen

The app runs in the four orientations. `tk insets` has the status bar, the Dynamic Island, and the bar of the home gesture, from the safe area of iOS. In landscape the Dynamic Island is at a side, and `tk insets` gives it as `left` or `right`.

```tcl
wm attributes . -orientation landscape
```

<!-- figure: ios-gallery-landscape | The gallery on an iPhone in landscape, with its two groups of widgets side by side | The gallery in landscape, with `wm attributes . -orientation landscape` at the end of the script. -->

The size of text of Dynamic Type scales the named fonts, such as `TkDefaultFont` ([The size of text](../phones.md#the-size-of-text)). The text is in the fonts of iOS: `TkDefaultFont` is SF Pro, and `TkFixedFont` is SF Mono.

## The iPad

On an iPad the app fills the screen. The window of the gallery is 1032 points wide in portrait, so it has two columns:

```sh
zig-out/bin/ztk --ios --device "iPad Pro 13-inch (M5)" examples/platform-gallery.tcl
```

<!-- figure: ios-gallery-ipad | The gallery on an iPad in portrait, in two columns | The gallery on an iPad. -->

The next page, [Menus](menus.md), shows the menus on iOS.
