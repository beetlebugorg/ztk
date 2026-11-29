# ztk::dnd and tkdnd::drop_target

A widget accepts drops of files and text from other apps with `tkdnd::drop_target`, the names of the `tkdnd` package of Tk. `ztk::dnd drag` drags files or text out of a window to other apps. A drag from one widget to another widget of the same app uses the bindings of the mouse.

## Synopsis

```tcl
tkdnd::drop_target register window ?types?
tkdnd::drop_target unregister window
ztk::dnd drag window ?-files list? ?-text string? ?-move bool?
```

## Accept files from a file manager

`register` puts a widget on the list of drop targets. `types` is a list of `DND_Files`, `DND_Text`, or `*` (both). The default is `*`. `unregister` removes the widget from the list.

When the user drops files on the widget, it gets `<<Drop:DND_Files>>`. `%D` is a Tcl list of the full paths of the files, with `/` between the parts on each platform. Read each file with the file commands.

```tcl
label .drop -text "Drop files here" -width 30 -height 6 -relief groove
pack .drop -padx 20 -pady 20
tkdnd::drop_target register .drop DND_Files
bind .drop <<Drop:DND_Files>> {
    set names {}
    foreach path %D { lappend names [file tail $path] }
    .drop configure -text [join $names \n]
}
```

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

A target gets `<<DropEnter>>` when a drag comes over it, `<<DropPosition>>` as the drag moves over it, and `<<DropLeave>>` when the drag goes off it, the user cancels the drag, or the user drops. Use them to mark the target:

```tcl
label .bin -text "Drop here" -width 30 -height 6 -relief groove -background white
pack .bin -padx 20 -pady 20
tkdnd::drop_target register .bin
bind .bin <<DropEnter>> {.bin configure -background lightyellow -relief sunken}
bind .bin <<DropLeave>> {.bin configure -background white -relief groove}
bind .bin <<Drop>> {.bin configure -text "Got it"}
```

At a drop, `<<DropLeave>>` comes first, so the look is back before `<<Drop>>` runs.

## Drag files or text to another app

`ztk::dnd drag` starts a drag of the system from a binding of `<B1-Motion>`. It runs until the user drops or cancels the drag. Then it gives the action of the target: `copy`, `move`, or `none`.

| Option | Value | Default |
|---|---|---|
| `-files list` | Full host paths of files to drag. | none |
| `-text string` | Text to drag. | none |
| `-move bool` | 1 offers a move to the target as well as a copy. | 0 |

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
    set action [ztk::dnd drag .file -files [list $::path] -move 1]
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

On a platform with no drag to other apps, `ztk::dnd drag` gives an error with the `errorCode` `ZTK DND UNAVAILABLE`. Catch it to keep one script for all platforms:

```tcl
if {[catch {ztk::dnd drag .quote -text [.quote get]} action]} {
    set action none
}
```

## Drag between widgets of one app

A drag inside the app uses the bindings of the mouse. The widget of the press gets each `<B1-Motion>` and the `<ButtonRelease-1>`, also when the pointer is over another widget. `winfo containing %X %Y` gives the widget under the pointer.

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

This pair of lists moves an item from one list to the other. During the drag, the list under the pointer changes its color, and the cursor changes:

```tcl
listbox .todo -height 6
listbox .done -height 6
.todo insert end "Write the report" "Call the bank" "Water the plants"
pack .todo .done -side left -padx 10 -pady 10

foreach lb {.todo .done} {
    bind $lb <ButtonPress-1> {set ::drag [list %W [%W nearest %y]]}
    bind $lb <B1-Motion> {
        set over [winfo containing %X %Y]
        foreach w {.todo .done} {
            set target [expr {$w eq $over && $w ne [lindex $::drag 0]}]
            $w configure -background [expr {$target ? "lightyellow" : "white"}]
        }
        %W configure -cursor hand2
    }
    bind $lb <ButtonRelease-1> {
        lassign $::drag from index
        set to [winfo containing %X %Y]
        foreach w {.todo .done} { $w configure -background white -cursor {} }
        if {$to in {.todo .done} && $to ne $from && [$from size] > 0} {
            $to insert end [$from get $index]
            $from delete $index
        }
    }
}
```

## Events and their data

| Event | When | Data |
|---|---|---|
| `<<DropEnter>>` | A drag comes over the target. | none |
| `<<DropPosition>>` | The drag moves over the target. | none |
| `<<DropLeave>>` | The drag goes off the target, the user cancels it, or the user drops. | none |
| `<<Drop:DND_Files>>` | The user drops files. | `%D`: a list of the full paths |
| `<<Drop:DND_Text>>` | The user drops text. | `%D`: the text |
| `<<Drop>>` | After the typed event of a drop. | `%D`: as in the typed event |

`%d` is the same as `%D`. The source gets the action of the target as the result of `ztk::dnd drag`.

## Platforms

| Platform | Drops from other apps | Drags to other apps |
|---|---|---|
| Windows | Yes, through OLE | Yes, through OLE |
| macOS | Yes: file URLs and plain text | Yes, with the icon of each file |
| Linux, Wayland | Yes, through the data device of the compositor | Yes, through the data device of the compositor |
| Linux, X11 | No | No |
| The web | No | No |

A drag between widgets of one app works on each platform, because it uses only the bindings of the mouse.

## Errors

- `bad window path name "W"`: no widget has the name.
- `bad type "T"`: a type other than `DND_Files`, `DND_Text`, or `*`.
- `this platform has no drops from other apps`: `tkdnd::drop_target register` on a backend with no drops.
- `ZTK DND UNAVAILABLE` (the `errorCode`): `ztk::dnd drag` on a backend with no drags.

The guides [On Windows](../windows.md) and [macOS features](../platforms/macos/features.md#drags-with-finder) give the details of each system.
