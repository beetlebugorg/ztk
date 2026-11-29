# On phones

ztk has backends for Android and iOS in progress (issues #305 and #306). This page has the parts that a script sees on both: touch, the life of the app, the insets of the screen, the soft keyboard, and the size of text. The two backends give the same events, so one script runs on both.

## Touch

The first finger on the screen is the pointer. It gives a `<Motion>` to its point and a press of button 1, then `<B1-Motion>` for each move, then a release of button 1 and a `<Leave>`. A button, a scrollbar, and each binding of button 1 work with no change. The other fingers give no events yet. A gesture of the system, such as a swipe from the edge or a call, cancels a touch: the press ends with a release and a `<Leave>`, so a grab ends.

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

The soft keyboard types into the entry, the spinbox, the combobox, or the text widget with the focus. A correction and a delete of a word come as presses of BackSpace and Delete, and a move of the cursor (a drag on the space bar) as presses of Left and Right, so the bindings of the widget do them. ztk gives the keyboard the text around the insert cursor, up to 256 characters on each side, for its corrections.

## The size of text

The size of text that the user chose in the settings of the system (the font scale of Android, Dynamic Type of iOS) scales the default size of the styles and the named fonts, such as `TkDefaultFont` and a font of `font create` with a size. A size in a `-font` value, such as `-font {Helvetica 12}`, stays as it is.
