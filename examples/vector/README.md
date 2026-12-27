# Vector

A drawing tool, and the sample app of the canvas of ztk. It draws
rectangles, ellipses, lines, polylines, polygons, freehand lines, and
text on a page, with snaps to the grid and to the other shapes, rulers,
groups, rotation, undo, and files. Each feature uses the canvas API: the
items of the canvas are the drawing, and the app keeps no copy of them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/site/shots/example-vector-dark.png">
  <img src="../../docs/site/shots/example-vector-light.png" width="960" alt="Vector: a column of tools, rulers, a page with a grid and a drawing of a sunset over a lake, the panel of properties, and a console">
</picture>

On a small screen, such as a phone, the window starts with the canvas
and the tools only, and the View menu shows the panel and the console:

<img src="../../docs/site/shots/example-vector-phone-light.png" width="260" alt="Vector on a phone: the tools and the canvas fill the screen">

`sh tests/apps.sh shots` from the root of the repository makes these
pictures again.

## Run it

From this folder:

```sh
ztk run
```

`ztk run` reads `ztcl.project`: the main script, the files of the app,
and the capabilities `file` and `channels` for Open and Save.

## Test it

```sh
ztk test --allow file,channels
```

The tests in `tests/` run in `ztk --headless`. `tests/doc.test` checks
the drawing format, and `tests/app.test` starts the app and draws with
events, as a user does; both have no capability. `tests/files.test` asks
for `file` and `channels` with the line `#: allow file channels`, which
`--allow` gives, and
saves, exports, and opens files in a temporary folder.

## Bundle it

| Platform | Command |
|---|---|
| This computer | `ztk bundle -o vector` |
| Linux, macOS, Windows | `ztk bundle --target x86_64-windows -o vector.exe` (any target of `ztk bundle --help`) |
| macOS app | `ztk bundle --target aarch64-macos -o Vector.app` |
| The web | `ztk bundle --target web -o Vector.zip` |
| iPhone and iPad | `ztk bundle --target aarch64-ios -o Vector.ipa` |
| Android | `ztk bundle --target aarch64-linux-android -o Vector.apk` |

On the web, Open and Save keep the drawings in the storage of the
browser (`tk documents`). The file box also opens a file of the device
and saves a copy to the downloads.

## The files

`main.tcl` only starts the app. Each part is a namespace in its own
file of `lib/`, in three folders:

- `lib/document/`: the drawing, its files, and the drawing at the start.
- `lib/canvas/`: the view of the canvas, the tools, and the edits.
- `lib/ui/`: the window, the menus, the console, the dock, and the
  panels of the dock in `lib/ui/panels/`.

| File | Namespace | What it does |
|---|---|---|
| `main.tcl` | `vector` | Loads the files and the style, and makes the window. |
| `lib/document/doc.tcl` | `vector::doc` | The drawing: a new shape with the style of the panel, the text format of a file, copies, and groups. |
| `lib/document/files.tcl` | `vector::files` | New, Open, Save, and the export to SVG, PDF, and PNG. |
| `lib/document/sample.tcl` | `vector::sample` | The drawing at the start. |
| `lib/canvas/view.tcl` | `vector::view` | The page, the grid, the rulers, the zoom, the pan, and the snap with its guides. |
| `lib/canvas/tools.tcl` | `vector::tools` | The drawing tools: a press, a drag, and a release for each tool, and the text entry. |
| `lib/canvas/edit.tcl` | `vector::edit` | Undo, redo, delete, duplicate, nudge, the order, and groups. |
| `lib/ui/window.tcl` | `vector::window` | The tool column, the canvas, the dock, and the console. |
| `lib/ui/dock.tcl` | `vector::dock` | The column of panels: fold, close, a drag to a new place, and the side of the window. |
| `lib/ui/panels/properties.tcl` | `vector::panel` | The Properties panel: fill, stroke, width, and opacity. |
| `lib/ui/panels/arrange.tcl` | `vector::arrange` | The Arrange panel: the order and the groups. |
| `lib/ui/panels/layers.tcl` | `vector::layers` | The Layers panel: a tree of the shapes and the groups, with an eye and a lock on each row. The arrow keys move through the rows, H hides or shows a row, L locks or unlocks it, and F2 or Return renames a group. |
| `lib/ui/keys.tcl` | `vector::keys` | The table of the actions: the keys, the menus, and the tooltips. |
| `lib/ui/icons.tcl` | `vector::icons` | The icons, as paths on a grid of 24. |
| `lib/ui/console.tcl` | `vector::console` | A console that draws with commands, in a safe interpreter with a compute limit. |
| `vector.css` | | The look, on the tokens of Ember, with no color of its own. |

## The canvas API, feature by feature

| Feature | Canvas API | File and proc |
|---|---|---|
| The page under the drawing | a layer with `-locked 1` below `default` | `view.tcl`, `create`, `page` |
| The grid | the option `-grid`, a locked layer | `view.tcl`, `apply` |
| Rulers | `ztk::canvas rulers` | `view.tcl`, `apply` |
| Zoom and pan | `view zoom`, `view box`, `scan` | `view.tcl`, `wheel`, `zoom`, `fit` |
| Snap to the grid and to the shapes | `snap -smart {edge center}`, `-exclude`, `-from` | `view.tcl`, `snap` |
| Guides of a snap | items in the locked layer `marks`, `history quiet` | `view.tcl`, `guides`, `sketch` |
| Select, move, resize, and rotate | `ztk::canvas select -rotate 1 -snap` | `tools.tcl`, `attach` |
| Groups | tags `group:N`, `ztk::canvas select -groups` | `doc.tcl`, `group`, `ungroup` |
| Undo and redo | `history on`, `history mark`, `history undo` | `edit.tcl`, `undo`, `redo` |
| The modified flag | `changes on`, `<<CanvasChanged>>` | `files.tcl`, `changed` |
| Opacity | the item option `-opacity` | `properties.tcl`, `apply` |
| Hide and lock a shape | the item option `-state` (`hidden`, `disabled`) | `layers.tcl`, `press`, `key`, `toggle` |
| Width that keeps its size at a zoom | the item option `-strokescale 0` | `view.tcl`, `sketch` |
| Export | `svg`, `pdf`, `image -box -zoom`, and `DOCUMENT export` with the types of the role `none` | `files.tcl`, `export`, `write`, `render` |
| Icons in the color of the text | `image create icon` | `icons.tcl`, `get` |
| Keys, menus, and tips from one table | `ztk::shortcut` | `keys.tcl`, `create`, `menus`, `tip` |
| New, Open, Save, and the title | `ztk::document` with `-type` | `files.tcl`, `create` |
| The types of the app, the files of a double-click, and Open Recent | `ztk::documents -types`, `-opencommand`, `recent menu`, the key `documents` of `ztcl.project` | `files.tcl`, `create`, `document`; `keys.tcl`, `menus` |
| A recovery file every 30 seconds, and the drawing of a crash at the start | `-autosave`, `ztk::documents recover` | `files.tcl`, `create`, `recover` |

## Changes to the canvas for this app

Where the app needed a work-around, the canvas got the feature
(ztk#2342):

- The option `-grid`, and the snap target `grid`. A smart guide on one
  axis leaves the other axis on the grid.
- `ztk::canvas select -rotate` and `-groups`.
- `history quiet`, so the guides of a snap make no undo step.
- `ztk::canvas select` works from a namespace with its own `bind`.
- `ztk::shortcut` (ztk#2344) and `ztk::document` (ztk#2345), with the
  document framework of ztk#2346: `ztk::documents` keeps the one
  document of a window with one window when `-opencommand` gives it and
  an open fails or the user cancels it.
