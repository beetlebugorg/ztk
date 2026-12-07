# Showcase

The three ztk projects of the gallery of the home page. Each folder is a
project with a `ztcl.project`, and each part of a window is a TclOO class
in its own file. Run one from its folder with `ztk run`.

| Folder | What it shows |
|---|---|
| [widgets](widgets/) | A sheet of the widgets of ztk in labeled cards: buttons, text input, choices, a slider and progress bars, tabs, a tree, a table, and a canvas. |
| [desktop](desktop/) | A mail client with sample data: a toolbar, a tree of folders, a list of messages, a preview, and a status bar. |
| [mobile](mobile/) | A trail log for a phone: a large title, a search field, a segmented control, a list, a switch, and a tab bar. |

`tools/showcase-shots.tcl` takes the pictures of the home page with
`ztk::snapshot`, in the light and the dark scheme:

```sh
ztcl --allow file,channels,exec --tclsh tools/showcase-shots.tcl zig-out/bin/ztk
```
