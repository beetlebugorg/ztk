# Accessible apps with ztk

An accessible app works with a screen reader, with the keyboard alone, and with the settings of the system for contrast, motion, and text size. ztk does a large part of this with no code. This page has what ztk does, what your script adds, and a checklist.

## What ztk does

| Part | What ztk does |
|---|---|
| Screen readers | Each Tk and ttk widget has a role, a name, and its states. [Does it work with screen readers?](faq.md#does-it-work-with-screen-readers) has the systems and the screen readers. |
| Names | The name of a widget is its `-text`, or the `-label` of a scale. A widget with none, such as an entry, takes the text of the label to its left on its row, or of the label above it, in the same parent. |
| Keyboard | Tab and Shift-Tab go through the widgets, and the widget with the focus has a ring. Space presses a button, the arrow keys move in a list, a tree, tabs, and a menu, and F10 opens the menu bar. |
| Dialogs | Tab stays in an open dialog, Escape cancels each dialog of the system, such as `tk_messageBox`, and the focus goes back to the widget that had it. |
| Settings of the system | The themes follow more contrast and less motion, and the fonts follow the text size, where [`ztk::has`](commands/has.md) gives 1 for the feature. |

## Give each control a name

A screen reader says the name of the widget with the focus. A button with only an icon has no text, so give it a name with [`ztk::accessible`](commands/accessible.md):

```tcl
button .fav -text ★ -command toggle
ztk::accessible .fav -name Favorite -description "Marks the item"
```

Put the label of an entry to its left or above it, in the same frame. A field with no such label needs a name:

```tcl
ttk::label .l -text Name
ttk::entry .name
ttk::entry .search
ztk::accessible .search -name Search
grid .l .name
grid .search -columnspan 2
```

A listbox, a tree, a text, and a notebook have no text of their own, so give them a name when no label is next to them.

## Say what changes

A screen reader reads the widget with the focus. A text that changes in another place, such as a status line, needs the role `status`, or `alert` for an error:

```tcl
label .status
ztk::accessible .status -role status
.status configure -text "3 files copied"
```

[`ztk::announce`](commands/announce.md) says a text that no widget shows.

## Keep the keyboard complete

- Tab goes through the widgets in the order of their creation. Create them in the order that a person reads them, or change the order with `raise` and `lower`.
- In a browser, Tab leaves the app at the last widget of the main window, and Shift-Tab at the first one, so a person with the keyboard reaches the rest of the page ([On the web](web.md#screen-readers)). A binding of your script for `<Tab>` keeps the key, unless it only gives the focus to the next widget, as the two bindings below do.
- `-takefocus 0` takes a widget out of the order. Use it only when the keyboard has another way to its action.
- In a text widget, Tab types a tab, and Control-Tab goes to the next widget, as in Tk. A browser has its own action for Control-Tab. For a short text field, and for an app in a browser, let Tab move the focus with the two bindings below. In the last text of the main window, Tab then goes to the next element of the page.

  ```tcl
  bind .t <Tab> {focus [tk_focusNext %W]; break}
  bind .t <Shift-Tab> {focus [tk_focusPrev %W]; break}
  ```

- A menubutton of Tk has `-takefocus 0`. A `ttk::menubutton` takes the focus.
- Each action of a mouse needs a key: a menu entry, a button, or a binding.

## Draw a widget on a canvas

A screen reader sees a canvas as one picture. It does not see the items. Give the canvas a name that says what it shows:

```tcl
canvas .chart -width 300 -height 120
ztk::accessible .chart -name "Sales by month" -description "The highest month is June"
```

Use a widget, not a canvas item, for a control. When a canvas has controls, take the focus with `-takefocus 1`, bind the keys, and draw a ring on the item that the keys move.

## Colors, motion, and size

- Show a state with a text or a shape as well as a color.
- Take the colors from the variables of the theme ([Styling](styling.md)), so the scheme of more contrast has an effect on your widgets.
- Read the colors of a canvas again at `<<AccessibilityChanged>>`.
- Use the named fonts, such as `TkDefaultFont`: they follow the text size of the system.

## Checklist

1. Put the mouse away. Reach each control with Tab, use it with the keys, and close each dialog.
2. The ring shows which widget has the focus at each step.
3. Each button with an icon, and each field with no label next to it, has a name.
4. A change of a status and each error is a live region.
5. Turn on the screen reader of the system, and do the main task of the app with it.
6. Turn on more contrast, less motion, and a large text size, and look at each window.

## What is missing

- The items of a canvas are not in the tree of a screen reader.
- On Android, TalkBack reads the native views of `ztk::android`, and not the Tk widgets.
- On X11, a screen reader does not see the widgets.
- The rows of a list, a tree, and a menu, and the value of a scale are in the tree of the web build. The desktop gives the widget with its role, its name, and its states.
