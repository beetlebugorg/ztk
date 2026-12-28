# Menus on Android

A phone has no menu bar and no right button. This page shows the Tk menus that work by touch on Android, and the long press that opens a context menu. A native screen shows its choices with [`ztk::android::alert`](../../commands/android/alert.md) and the actions of the rows of a [list screen](../../commands/android/listscreen.md).

## Menus by touch

A tap on a `menubutton` or a `ttk::menubutton` opens its menu as a menu of Android (`PopupMenu`), with the look and the font size of the system. A tap on an item chooses it, and Back or a tap out of the menu closes it. In the menu:

- A check entry has a check box, and the radio entries of a group have radio buttons, with the value of the variable checked.
- A separator is a line between two groups of items.
- A cascade opens its submenu in place of the menu, and runs its `-postcommand` first.
- A tap on a disabled entry runs no command.
- The accelerator, the underline, the column break, and the colors and the font of an entry do not show.

A `ttk::combobox` opens its list in the window, drawn by ztk with the look of the theme.

```tcl
ttk::menubutton .fruit -text "Fruit: Plums" -menu .fruit.m
menu .fruit.m -tearoff 0
foreach f {Apples Pears Plums Cherries} {
    .fruit.m add command -label $f -command [list .fruit configure -text "Fruit: $f"]
}
pack .fruit -padx 20 -pady 20
```

<!-- figure: android-gallery-menu | The gallery after a tap on its menubutton: the menu of fruit opens below the button | The menu of a ttk::menubutton on an Android phone. -->

An option menu of `tk_optionMenu` opens the same menu at its button, with the current value checked.

## In place of a menu bar

`-menu` gives a toplevel a menu bar as a row at the top of the window, as on Linux, and a tap on an entry of the bar opens its cascade as a menu of Android. The row starts below the status bar, at the top of `tk insets`, and the widgets of the toplevel start below the row: a script with a menu bar does not pad the top with `tk insets`. A phone has little room, so put the commands of an app in a `ttk::menubutton` or in buttons. One script can do both:

```tcl
if {[tk touchscreen]} {
    ttk::menubutton .more -text "More" -menu .m
    pack .more -anchor e -padx 8 -pady 8
} else {
    . configure -menu .bar
}
```

`.m` and `.bar` are menus of the script.

## Lists

The list of a `ttk::combobox` is a menu of Android too: a radio item for each value, with the current value checked, below the combobox. A tap on a read-only combobox opens it, and so does a tap on the arrow of an editable one. A tap on an item sets the text and sends `<<ComboboxSelected>>`, as a click on a row of the drawn list does, and Back closes the list with no change. A long list scrolls. A `tk_optionMenu` is a menu button, so its menu is native as in [Menus by touch](#menus-by-touch).

```tcl
ttk::combobox .size -state readonly -values {Small Medium Large}
.size current 1
bind .size <<ComboboxSelected>> {puts "size: [.size get]"}
pack .size -padx 20 -pady 20 -fill x
```

The script needs no change: the same combobox draws its own list on a desktop. The menu is `.ztk_combo_list`, a child of `.` that ztk makes again at each open.

## Context menus

A long press is button 3 on a widget with a binding of button 3. So the context menu of a desktop app opens on a phone with no change:

```tcl
menu .ctx -tearoff 0
.ctx add command -label Copy -command {puts copy}
.ctx add command -label Delete -command {puts delete}
listbox .l
pack .l -fill both -expand 1
.l insert end Apples Pears Plums
bind .l <Button-3> {tk_popup .ctx %X %Y}
```

The menu opens under the finger. A tap on an entry picks it, and a tap out of the menu closes it. [A long press](../phones.md#a-long-press) has the details.

The next page, [Android features](features.md), shows the renderer, the files, and the life of an app.
