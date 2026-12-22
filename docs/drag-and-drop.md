# Drag and drop

This guide shows drops of files and text on a widget, drags from a widget to other apps, and drags between widgets of one app. A widget accepts drops with [`tkdnd::drop_target`](commands/tkdnd/drop_target.md), and a drag starts with [`ztk::dnd drag`](commands/dnd.md).

## Accept files from a file manager

`register` puts a widget on the list of drop targets. `types` is a list of `DND_Files`, `DND_Text`, or `*` (both). The default is `*`. `unregister` removes the widget from the list.

When the user drops files on the widget, it gets `<<Drop:DND_Files>>`. `%D` is a Tcl list of the full paths of the files, with `/` between the parts on each platform. `ztk::dnd read path` gives the bytes of a file as a binary string. It also works in a browser, where a dropped file has no path on the disk ([In a browser](#in-a-browser)).

```tcl
label .drop -text "Drop files here" -width 30 -height 6 -relief groove
pack .drop -padx 20 -pady 20
tkdnd::drop_target register .drop DND_Files
bind .drop <<Drop:DND_Files>> {
    set lines {}
    foreach path %D {
        set name [lindex [split $path /] end]
        lappend lines "$name: [string length [ztk::dnd read $path]] bytes"
    }
    .drop configure -text [join $lines \n]
}
```

A dropped image shows with `image create photo -data [ztk::dnd read $path]`.

A drop goes to the widget under the pointer. When that widget is not a target for the type of the data, the drop goes to the nearest parent that is. So a target frame also gets the drops on its children.

## Accept text

A target of `DND_Text` gets `<<Drop:DND_Text>>`, and `%D` is the text. This text widget inserts the dropped text at the end:

```tcl
text .notes -width 40 -height 8
pack .notes -padx 10 -pady 10
tkdnd::drop_target register .notes DND_Text
bind .notes <<Drop:DND_Text>> {.notes insert end %D}
```

One target can take both types. The name of the typed event gives the type. `<<Drop>>` comes after the typed event of each drop.

```tcl
label .any -text "Drop files or text" -width 30 -height 4 -relief groove
pack .any -padx 20 -pady 20
tkdnd::drop_target register .any {DND_Files DND_Text}
bind .any <<Drop:DND_Files>> {.any configure -text "[llength %D] files"}
bind .any <<Drop:DND_Text>> {.any configure -text "[string length %D] characters"}
```

To try a binding with no drag, send the event to the widget. `-data` gives `%D`:

```tcl
event generate .any <<Drop:DND_Files>> -data [list /tmp/a.txt /tmp/b.png]
```

## Show where a drop goes

A target gets `<<DropEnter>>` when a drag comes over it, `<<DropPosition>>` as the drag moves over it, and `<<DropLeave>>` when the drag goes off it, the user cancels the drag, or the user drops. Use them to mark the target. A style class with the colors of the theme ([`ztk::class`](commands/class.md)) keeps the target readable in the light and the dark scheme:

```tcl
ztk::style add {
    .drop { background-color: var(--ring-soft); border: 2px solid var(--accent); }
}
label .bin -text "Drop here" -width 30 -height 6
pack .bin -padx 20 -pady 20
tkdnd::drop_target register .bin
bind .bin <<DropEnter>> {ztk::class .bin add drop}
bind .bin <<DropLeave>> {ztk::class .bin remove drop}
bind .bin <<Drop>> {.bin configure -text "Got it"}
```

A fixed color such as `-background white` stays white in the dark scheme, where the text of the theme is light.

At a drop, `<<DropLeave>>` comes first, so the look is back before `<<Drop>>` runs.

## Drag files or text from a widget

`ztk::dnd drag` starts a drag from a binding of `<B1-Motion>`. The drag ends when the user releases the button over a target, or cancels the drag. Then `-command` runs with the action of the target appended: `copy`, `move`, or `none`.

| Option | Value | Default |
|---|---|---|
| `-files list` | Full host paths of files to drag. | none |
| `-text string` | Text to drag. | none |
| `-move bool` | 1 offers a move to the target as well as a copy. | 0 |
| `-command script` | Runs at the end of the drag, with the action appended. | none |

On Windows, macOS, Wayland, and X11, the drag is a drag of the system, and it can go to other apps. `ztk::dnd drag` then runs until the drag ends, and it also gives the action as its result. On the other platforms, the drag goes only to the targets of the app. `ztk::dnd drag` then returns at once with an empty result, and the drag follows the pointer until the release. Escape cancels it. `ztk::has drag-out` is 1 when a drag can go to other apps. Use `-command` for the action, so that one script works on each platform.

A drag that starts in an event of `ztk::inject` stays in the app on each platform, as on the other platforms above. The drag of the system follows the real mouse, and a test that drives the app has no button of it down. `tests/dnd-inject.tcl` is an example of such a test.

This label drags a file to a file manager. The drag starts after the pointer moves 6 pixels with the button down, so a click stays a click:

```tcl
set path [file normalize notes.txt]
label .file -text [file tail $path] -relief raised -padx 8 -pady 4
pack .file -padx 20 -pady 20

bind .file <ButtonPress-1> {set ::start [list %x %y]}
bind .file <B1-Motion> {dragFile %x %y}
proc dragFile {x y} {
    lassign $::start x0 y0
    if {abs($x - $x0) + abs($y - $y0) < 6} return
    ztk::dnd drag .file -files [list $::path] -move 1 -command dragEnded
}
proc dragEnded {action} {
    if {$action eq "move"} { .file configure -text "Moved" }
}
```

For text, give `-text`. In an entry, `<B1-Motion>` selects text, so this entry starts the drag with the Alt key:

```tcl
entry .quote -width 30
.quote insert 0 "Text to drag"
pack .quote -padx 20 -pady 20
bind .quote <Alt-B1-Motion> {ztk::dnd drag .quote -text [.quote get]}
```

## Drag between widgets of one app

A drop target of the app gets a drag of `ztk::dnd drag` from another widget of the app. The events and the data are the same as for a drop from another app. This pair of lists moves a task from one list to the other. The list under the pointer has the class `drop` during the drag:

```tcl
ztk::style add {
    .drop { background-color: var(--ring-soft); border: 2px solid var(--accent); }
}
listbox .todo -height 6 -exportselection 0
listbox .done -height 6 -exportselection 0
.todo insert end "Write the report" "Call the bank" "Water the plants"
pack .todo .done -side left -padx 10 -pady 10

foreach lb {.todo .done} {
    tkdnd::drop_target register $lb DND_Text
    bind $lb <ButtonPress-1> {set ::from [list %W [%W nearest %y]]}
    bind $lb <B1-Motion> {startDrag}
    bind $lb <<DropEnter>> {ztk::class %W add drop}
    bind $lb <<DropLeave>> {ztk::class %W remove drop}
    bind $lb <<Drop:DND_Text>> {
        if {"%W" ne [lindex $::from 0]} { %W insert end %D; set ::moved 1 }
    }
}
proc startDrag {} {
    lassign $::from lb index
    if {[$lb size] == 0} return
    set ::moved 0
    ztk::dnd drag $lb -text [$lb get $index] -move 1 -command [list endDrag $lb $index]
}
proc endDrag {lb index action} {
    if {$action eq "move" && $::moved} { $lb delete $index }
}
```

On a touch screen, a finger is the pointer with button 1, so the same bindings drag with a finger.

A drag inside one widget can use the bindings of the mouse only. The widget of the press gets each `<B1-Motion>` and the `<ButtonRelease-1>`, also when the pointer is over another widget. `winfo containing %X %Y` gives the widget under the pointer.

This list changes the order of its items as the user drags an item up or down:

```tcl
listbox .list -height 5
.list insert end Apples Bread Cheese Dates Eggs
pack .list -padx 10 -pady 10

bind .list <ButtonPress-1> {set ::from [.list nearest %y]}
bind .list <B1-Motion> {
    set to [.list nearest %y]
    if {$to != $::from} {
        set item [.list get $::from]
        .list delete $::from
        .list insert $to $item
        .list selection clear 0 end
        .list selection set $to
        set ::from $to
    }
}
```

## The drag picture

During a drag, a picture of the dragged items follows the pointer. A list, a tree, a text, an entry, and a canvas draw the real item: the row of a listbox or of a `ttk::treeview` with its text, the selected lines of a text with their fonts, the selected text of an entry, a `ttk::entry`, a combobox, or a spinbox, or the item of a canvas. The widget draws it at the scale of the screen, so it is sharp on a high-density display. Another widget gives a picture of the whole widget.

- On macOS the drag of the system to other apps shows the same picture; on Windows and Wayland it shows the picture of the platform for now, and on X11 the shape of the pointer.
- The drag takes the selection when the press is on a selected row, and else the row under the press. More than one item makes a stack of up to three, with a badge of the count.
- The picture has a soft shadow that grows at the start, a little transparency so the target stays visible, and the point of the grab under the pointer.
- When no target takes the drop, or Escape ends the drag, the picture moves back to the source. With reduced motion it goes at once.
- The source widget has the class `dnd-source` during the drag, so a style sheet can show it, for example `.dnd-source { opacity: 0.5; }`.
- The pointer shows `grabbing` over a target that accepts the data and `not-allowed` elsewhere.
- `-image PHOTO` shows a photo in place of the items, centered on the pointer.

```tcl
image create photo note -width 24 -height 24
note put #3b82f6 -to 0 0 24 24
label .card -text "Drag me" -relief raised -padx 8 -pady 4
pack .card -padx 20 -pady 20
bind .card <B1-Motion> {ztk::dnd drag .card -text "a card" -image note}
```

### The insert line

While an in-app drag is over a listbox or a `ttk::treeview` that is a drop target, a line in the accent color of the theme shows the gap where the drop goes: before the row under the pointer when the pointer is in the upper half of the row, else after it. In a tree the line starts at the left of the item, so it shows its level. The drop script finds the same gap: the row of `nearest %y` (or `identify item`), and its `bbox`.

## In a browser

In the web build, the canvas of the app accepts drops of files and text from the desktop and from other pages, when a widget of the app is a drop target.

- A dropped text gives `<<Drop:DND_Text>>`. A drop of links with no plain text gives the links, one on each line.
- A browser gives a dropped file as a name and its bytes, with no path on the disk. The web build keeps the files of each drop in memory, in a folder of its own such as `//zipfs:/drop/1/`. `%D` has the paths in that folder, for example `//zipfs:/drop/1/notes.txt`. `ztk::dnd read` gives the bytes. The folder is read-only.
- A file can be at most 16 MiB, and the files of one drop at most 32 MiB and 64 files. A file past a limit is not part of the drop.
- The files of the last 4 drops stay readable. A newer drop removes the files of the oldest drop.
- A script reads only the files that the user dropped. `ztk::dnd read` of another path gives an error.

A drag of `ztk::dnd drag` goes to the drop targets of the app, by mouse and by touch. A drag out of the page to the desktop or to another page is not available. A browser starts such a drag only from its own drag gesture on an element of the page, and the canvas draws the widgets as pixels, so the browser has no element to drag.

## See also

- [`tkdnd::drop_target`](commands/tkdnd/drop_target.md): the events and their data.
- [`ztk::dnd`](commands/dnd.md): the options of a drag, and the platforms.
- [Windows features](platforms/windows/features.md#drags-with-explorer), [Linux features](platforms/linux/features.md#drags-with-other-apps), and [macOS features](platforms/macos/features.md#drags-with-finder).
