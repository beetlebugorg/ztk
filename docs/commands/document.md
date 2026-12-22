# `ztk::document`

Keeps the state of a document that the app opens and saves: the path, the modified flag, the title of the window, and the question before a change is lost.

## Synopsis

```tcl
ztk::document create NAME ?-option VALUE ...?
NAME new
NAME open ?PATH?
NAME save
NAME saveas
NAME export ?TYPE? ?PATH?
NAME revert
NAME close
NAME modified ?BOOLEAN?
NAME change done|undone|redone|cleared
NAME path
NAME cget -option
NAME configure ?-option? ?VALUE -option VALUE ...?
NAME destroy
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `create NAME` | subcommand | | Makes the document and the command NAME, and gives NAME. With a window, it sets the title and the close button of the window. |
| `-window` | widget | `.` | The toplevel of the document. Its title shows the name of the document, and its close button runs `close`, then destroys the window when `close` gives 1. An empty value has no window. |
| `-app` | text | | The name of the app in the title: "NAME - APP". |
| `-filetypes` | list | | The file types of the file dialogs, as for `tk_getOpenFile`. |
| `-defaultextension` | text | | The extension that `tk_getSaveFile` adds, such as `.txt`. |
| `-initialdir` | path | | The first folder of the file dialogs. |
| `-read` | command | | Reads the file. ztk calls it with the path, and then the type when the document has a `-type`. |
| `-write` | command | | Writes the file. ztk calls it with a path, and then the type when the document has a `-type`. The path is the path of the document, or of a new file for an atomic save. |
| `-new` | command | | Empties the data of the app for a new document. ztk calls it with no argument. |
| `-changed` | command | | Runs after each change of the modified flag or the path, with no argument. |
| `-history` | widget | | A text widget or a canvas whose undo history sets the modified state, with no script: an undo back to the last save clears the mark. A canvas needs `CANVAS history on`. |
| `-type` | text | | The name of the document type, one of the `-types` of [`ztk::documents`](documents.md). A document with a type passes it to `-read` and `-write` after the path, and `open` and `saveas` set it from the extension of the file. Empty is no type: `-read` and `-write` get the path alone. |
| `-autosave` | integer | `0` | Seconds from a change to the write of a recovery file in the data folder of the app (`tk appdata`), with `-write`. 0 is no autosave. A save point and a clean close delete the file, and [`ztk::documents recover`](documents.md) lists the files of a run that crashed. It needs the file capability. |
| `new` | subcommand | | Runs `-new`. The document is then untitled and not modified. |
| `open ?PATH?` | subcommand | | Runs `-read PATH`. With no PATH, it asks for a file with `tk_getOpenFile`. The path is then PATH and the document is not modified. |
| `save` | subcommand | | Runs `-write` with the path. An untitled document runs `saveas`. |
| `saveas` | subcommand | | Asks for a path with `tk_getSaveFile` and runs `-write` with it. The path is then the new path. With no `-filetypes`, the dialog lists the `editor` types of `ztk::documents -types`, the type of the document first. A save as another type changes the type of a document that has one. |
| `export ?TYPE? ?PATH?` | subcommand | | Writes a copy with `-write PATH TYPE`, with no change of the path, the type, or the modified state. TYPE is a type with the role `editor` or `none`. With no PATH, it asks with `tk_getSaveFile`; with no TYPE, the type comes from the extension of PATH. |
| `revert` | subcommand | | Runs `-read` with the path again. A modified document first asks "Revert to the saved version of NAME?" with `tk_messageBox -type okcancel`. The document is then not modified. |
| `close` | subcommand | | Asks to save a modified document and changes no other state. |
| `modified ?BOOLEAN?` | subcommand | | Gives the modified flag, or sets it. A change marks the title. `modified 0` makes a save point, and `modified 1` marks the document until the next save point. |
| `change KIND` | subcommand | | Counts a change, for an app with its own undo stack: `done` and `redone` add one, `undone` takes one away, and `cleared` makes a save point. Gives the modified flag. |
| `path` | subcommand | | Gives the path, or an empty string for an untitled document. |
| `cget`, `configure` | subcommand | | Give and set the options. `configure` with no option gives a list of each option and its value. |
| `destroy` | subcommand | | Removes the document and its command, and gives the close button back to the window. `rename NAME {}` does the same. |

The app reads and writes the files. `-read` and `-write` get a path, so a format of bytes works too. Each command option is a command prefix, and runs at the global level.

`new`, `open`, and `close` of a modified document first ask "Save the changes to NAME?" with `tk_messageBox -type yesnocancel`. Yes runs `save`, and no goes on. Cancel, or a `save` that ends with a cancel, stops the action.

A document counts its changes, as NSDocument does. A save, an open, `new`, and `change cleared` make a save point. The document is modified when its count is not the count of the save point, or when the position of the undo history of `-history` is not the one of the save point. So an undo back to the save point clears the mark, and a redo marks it again. A new change after an undo past the save point makes the save point unreachable: the document stays modified until the next save. The text widget and the canvas tell the document of each change of their history, and the document looks at the next idle time.

A document with a path watches its file when the app has the file capability, with `ztcl::watch` (inotify on Linux, FSEvents on macOS, `ReadDirectoryChangesW` on Windows), or with a look at the file every two seconds where the platform has no watch. A change by another program sends `<<DocumentChanged>>` to the window, and a deletion sends `<<DocumentDeleted>>`, with the path in `%d`. With no binding of the event on a tag of the window, ztk asks "The file NAME changed on disk. Reload it?" with `tk_messageBox -type yesno`: yes reads the file again, and no keeps the document as modified. A deleted file marks the document as modified. An own save changes nothing, and one change gives one event or one question.

A save is atomic when the app has the file capability: `-write` gets the path of a new hidden file in the folder of the file. When it returns, ztk gives the new file the permissions of the old one and renames it over the old one, so a crash or a full disk during a save leaves the old file whole. An error of `-write` deletes the new file. Without the capability, `-write` gets the path itself.

The title of the window is "NAME - APP", where NAME is the last part of the path, or "Untitled". A modified document has the mark of the platform: `wm attributes W -modified 1` on macOS, and a `*` before the title on the other systems.

After `open`, `save`, and `saveas`, the file goes into the recent documents of the system ([`ztk::recent`](recent.md)) when the platform has the list and the file commands use the real paths of the host.

## Return value

`new`, `open`, `save`, `saveas`, `export`, `revert`, and `close` give 1 when the action is done, and 0 after a cancel. `modified` and `change` give 0 or 1. `create` gives NAME. The other subcommands give an empty string, an option value, or the path.

## Errors

| Error | When |
|---|---|
| The error of `-read`, `-write`, or `-new` | The command failed. The path and the modified flag stay as they were, and a failed save leaves the old file. |
| `command "NAME" already exists` | `create` with the name of a command. |
| `unknown option "X"` | An unknown option. A bad pair changes no option. |
| `bad window "W": must be a toplevel` | `-window` with a widget that is not a toplevel, or no widget. |
| `expected boolean value but got "X"` | `modified` with a value that is not a boolean. |
| `bad change "X": must be done, undone, redone, or cleared` | `change` with another word. |
| `bad history "W": must be a text or a canvas` | `-history` with another widget. |
| `bad window path name "W"` | `-history` with no widget. |
| `bad autosave "X": must be a count of seconds` | `-autosave` with a value that is not a count. |
| `cannot make the folder of the recovery files in "DIR"` | An autosave with a data folder that ztk cannot write. It is a background error. |
| `document "NAME" has no file to revert to` | `revert` of an untitled document. |
| `document "NAME" has no -write` | `export` of a document with no `-write`. |
| `no document type "X" to export` | `export` with a type that the app does not have, or a type with the role `viewer`. |
| `no document type for "PATH"` | `export` with no TYPE, and a PATH whose extension is not the extension of a type. |
| `bad option "X": must be change, close, cget, configure, destroy, export, modified, new, open, path, revert, save, or saveas` | An unknown subcommand of NAME. |
| `bad option "X": must be create` | An unknown subcommand of `ztk::document`. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes: the file dialogs and the message box of the system, and the recent documents of the shell. |
| macOS | Yes: the dot of `wm attributes -modified` in the close button. |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | Yes: the file dialogs give the files in memory of the page. |
| iOS, Android | Yes |
| Headless | Yes: `ztk::inject TOP dialog` answers each question. |

## Example

<!-- widget: document; needs: ztk::document; frames: 6; shot: .t insert end "Plant the tomatoes."; update; set ::ztk::priv::dialogs_in_window 1; after 60000 {}; after 0 {catch {doc close}} -->
```tcl
proc readFile {path} {
    set f [open $path]
    .t replace 1.0 end [read $f]
    close $f
    .t edit reset
}
proc writeFile {path} {
    set f [open $path w]
    puts -nonewline $f [.t get 1.0 end-1c]
    close $f
}
proc clear {} {
    .t delete 1.0 end
    .t edit reset
}
proc showTitle {} {
    .title configure -text [wm title .]
}
label .title -anchor w
frame .bar
button .bar.new -text New -command {doc new}
button .bar.open -text Open… -command {doc open}
button .bar.save -text Save -command {doc save}
pack .bar.new .bar.open .bar.save -side left -padx {0 6}
text .t -width 30 -height 5 -undo 1
pack .title .bar -fill x -padx 8 -pady {8 0}
pack .t -fill both -expand 1 -padx 8 -pady 8
# -history: each edit, undo, and redo of .t sets the modified state.
ztk::document create doc -app Notes -filetypes {{Text .txt}} -defaultextension .txt \
    -read readFile -write writeFile -new clear -changed showTitle -history .t
showTitle
```

![A window of a notes app with the title *Untitled - Notes and the buttons New, Open, and Save, under the question Save the changes to Untitled? with the buttons Yes, No, and Cancel](../site/shots/widget-document-light.png)

The label at the top shows the title of the window, which the picture does not draw. The same document in each language:

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
proc readFile {path} { puts "read $path" }
proc writeFile {path} { puts "write $path" }
ztk::document create doc -app Notes -defaultextension .txt -read readFile -write writeFile
doc modified 1
label .l -text "Unsaved changes"
pack .l
```

<!-- tab: Zig -->

```zig
const Files = struct {
    fn read(_: *Files, e: ztk.Data) void {
        std.debug.print("read {s}\n", .{e.data});
    }
    fn write(_: *Files, e: ztk.Data) void {
        std.debug.print("write {s}\n", .{e.data});
    }
};
var files: Files = .{};
_ = try ui.documentCreate(.{ .name = "doc", .app = "Notes", .defaultextension = ".txt" });
try ui.documentSetReadCommand("doc", .from(&files, Files.read));
try ui.documentSetWriteCommand("doc", .from(&files, Files.write));
try ui.documentSetModified("doc", true);
const l = try ztk.Label.create(&ui, ui.root(), .{ .text = "Unsaved changes" });
try l.widget.pack(.{});
```

<!-- tab: Go -->

```go
ztk.DocumentCreate("doc", ztk.DocumentOptions{App: ztk.Ptr("Notes"), Defaultextension: ztk.Ptr(".txt")})
ztk.DocumentSetReadCommand("doc", func(_ ztk.Widget, path string) { fmt.Println("read", path) })
ztk.DocumentSetWriteCommand("doc", func(_ ztk.Widget, path string) { fmt.Println("write", path) })
ztk.DocumentSetModified("doc", true)
l, _ := ztk.NewLabel(ztk.Root(), ztk.LabelOptions{Text: ztk.Ptr("Unsaved changes")})
l.Pack(ztk.Pack{})
```

<!-- tab: Rust -->

```rust
ztk.document_create("doc", DocumentOptions { app: Some("Notes".into()), defaultextension: Some(".txt".into()), ..Default::default() })?;
ztk.document_set_read_command("doc", Box::new(|_, path| println!("read {path}")))?;
ztk.document_set_write_command("doc", Box::new(|_, path| println!("write {path}")))?;
ztk.document_set_modified("doc", true)?;
let l = ztk.label(&ztk.root(), LabelOptions { text: Some("Unsaved changes".into()), ..Default::default() })?;
l.w.pack(Pack::default())?;
```

<!-- end tabs -->

## See also

- [`ztk::documents`](documents.md)
- [`ztk::recent`](recent.md)
- [`tk_getOpenFile`, `tk_getSaveFile`, and `tk_messageBox`](../widgets/dialogs.md)
- [`ztk::inject`](inject.md)
