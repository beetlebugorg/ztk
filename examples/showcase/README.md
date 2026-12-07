# Showcase

The four ztk projects of the gallery of the home page. Each folder is a
project with a `ztcl.project`, and each part of a window is a TclOO class
in its own file. Run one from its folder with `ztk run`.

| Folder | What it shows |
|---|---|
| [widgets](widgets/) | A sheet of the widgets of ztk in labeled cards: buttons, text input, choices, a slider and progress bars, tabs, a tree, a table, and a canvas. |
| [desktop](desktop/) | A mail client with sample data: a toolbar, a tree of folders, a list of messages, a preview, and a status bar. |
| [ios](ios/) | A trail log for iOS with the native views of `ztk::ios`: a tab screen, a navigation stack, a list with a search field, and a form with a text field, a segmented control, and a switch. |
| [android](android/) | The same trail log for Android, with the native views of `ztk::android`. |

`tools/showcase-shots.tcl` takes the pictures of the home page with
`ztk::snapshot`, in the light and the dark scheme:

```sh
ztcl --allow file,channels,exec,env --tclsh tools/showcase-shots.tcl zig-out/bin/ztk
```

It takes the pictures of ios in the booted iPhone of the Simulator and
those of android on the device of adb; the top of the tool has the
details.
