# The source of ztk

ztk runs Tk scripts in a window that it draws itself. This folder has the toolkit, the `ztk` program, the web build, and the C library. A script talks to the Tcl commands here. They change a tree of widgets, and each frame turns that tree into a picture.

Most of the core is still in loose files at the top of this folder. The table below puts them in groups by job. The groups are a reading aid: the areas that the tools check are in [tools/modmap.areas](../tools/modmap.areas). [docs/dev/architecture.md](../docs/dev/architecture.md) has the target folders. Its table is older than some files here and does not list them.

## How a click becomes a new picture

1. A backend in [platform/](platform) turns a message of the system into an `Event` ([base/event.zig](base/event.zig)).
2. `App.handleEvent` in [app.zig](app.zig) gives it to `handleIn` in [dispatch.zig](dispatch.zig), which finds the widget under the pointer.
3. `deliver` in [bind.zig](bind.zig) runs the matching script of each bind tag of the widget. The tag `Button` has the behavior of a button, in [widgets/button.zig](widgets/button.zig).
4. That code runs the `-command` of the button. Each change calls `Widget.invalidate`, which marks what is out of date: the style, the size, the layout, or the paint.
5. `App.frame` does only the marked work: it computes the styles ([style.zig](style.zig)), runs the layout ([layout.zig](layout.zig)), and calls the `paint` function of the widgets.
6. The paint adds rectangles, glyphs, and images to a scene ([scene.zig](scene.zig)). A renderer in [render/](render) draws the scene on its own thread.

To learn the code, read the top comment of `widget.zig`, then all of `widgets/button.zig`, then `App.frame`.

## The folders

| Folder | What is in it |
|---|---|
| [api/](api) | The typed Zig API, and the model that the C, Go, and Rust bindings come from. |
| [base/](base) | Small types and formats with no widget: points, colors, events, key names, image codecs. |
| [sys/](sys) | Calls to the operating system: Objective-C, COM, Linux, clocks, the ELF loader. |
| [platform/](platform) | One backend for each window system, behind `platform/platform.zig`. |
| [render/](render) | The renderers: Vulkan, Direct3D 12, Metal, and the CPU. |
| [text/](text) | Fonts, shaping, and the glyph atlas. |
| [draw/](draw) | The drawing API: paths, strokes, SVG, and PDF pages. |
| [css/](css), [themes/](themes) | The CSS parser, and the style sheets that ship with ztk. |
| [widgets/](widgets), [text_widget/](text_widget), [ttk/](ttk) | The classic widgets, the buffer of the `text` widget, and the themed widgets. |
| [canvas/](canvas), [term/](term), [webview/](webview) | Three large widgets: the canvas, the terminal, and the web view. |
| [native/](native), [osk/](osk), [game/](game) | The native views of a phone, the on-screen keyboard, and `ztk::game`. |
| [library/](library) | The parts of ztk that are written in Tcl. |
| [bundle/](bundle) | The file formats and tools of `ztk bundle`. |
| [tests/](tests) | Most tests of the widgets and the commands, and the tests that use more than one module. |

## The loose files

| Job | Files |
|---|---|
| Entry points: the program, the module, the Zig API, the web, Android, the Raspberry Pi image, and the C library | `main.zig`, `ztk.zig`, `api.zig`, `web.zig`, `web_ext_none.zig`, `android_main.zig`, `pi.zig`, `libztk.zig`, `libztk_tk.zig`, `abi.zig`, `abi_export.zig`, `backend.zig` |
| The app, the widget tree, and options | `app.zig`, `widget.zig`, `options.zig`, `optiondb.zig`, `varlink.zig`, `compact.zig`, `stats.zig` |
| More than one app in a process, `load {} Tk`, and `toplevel -use` | `hub.zig`, `childapp.zig`, `tkload.zig`, `embed.zig`, `xembed.zig` |
| Events, focus, and the event loop | `dispatch.zig`, `bind.zig`, `focus.zig`, `grab.zig`, `gesture.zig`, `textinput.zig`, `loop.zig`, `chanwake.zig` |
| Layout and scrolling | `layout.zig`, `pack.zig`, `place.zig`, `grid.zig`, `grid_solve.zig`, `flex.zig`, `flex_solve.zig`, `scroll.zig` |
| Style, animation, and paint | `style.zig`, `anim.zig`, `animate.zig`, `paint.zig`, `scene.zig`, `path.zig`, `layers.zig`, `record.zig`, `segments.zig` |
| Images and drawing | `image.zig`, `imagefile.zig`, `icon.zig`, `tkicons.zig`, `photo_ops.zig`, `photo_export.zig`, `photo_list.zig`, `drawcmd.zig`, `scenecmd.zig`, `pdfview.zig` |
| Windows, and what ztk draws over or around the widgets | `wm.zig`, `titlebar.zig`, `titlebar_content.zig`, `chrome.zig`, `splash.zig`, `popover.zig`, `toast.zig`, `lens.zig`, `lift.zig`, `lamplight.zig` |
| Command registration, and small commands of Tk | `cmds.zig`, `fontcmd.zig`, `clipboard.zig`, `attribtable.zig`, `cluster.zig`, `pkgconfig.zig`, `locale.zig`, `complete.zig`, `testcmds.zig` |
| Dialogs, drag and drop | `dialogs.zig`, `filedialog.zig`, `dnd.zig`, `dragimage.zig`, `dropline.zig` |
| Documents and shortcuts of an app | `document.zig`, `documents.zig`, `recents.zig`, `recovery.zig`, `shortcut.zig` |
| Services of the system | `a11y.zig` (screen readers), `spell.zig`, `hotkey.zig`, `tray.zig`, `taskbar.zig`, `recent.zig`, `share.zig`, `macapi.zig`, `winapi.zig`, `scriptpaths.zig` |
| WebAssembly apps | `wasmapp.zig` |
| `ztk run`, `ztk test`, and permissions | `runproject.zig`, `testproject.zig`, `runperm.zig`, `capask.zig` |
| Debugging and `ztk top` | `debug.zig`, `debugdiff.zig`, `debugtrace.zig`, `checks.zig`, `inject.zig`, `snapshot.zig`, `errreport.zig`, `observe.zig`, `observedata.zig`, `topclient.zig` |
| `ztk bundle`, and builds with a part left out | `bundle.zig`, `appbin.zig`, `machosign.zig`, `peres.zig`, `pesign.zig`, `features.zig`, `features_table.zig` |
| The test harness | `testing.zig` |

## Where to look

| To change | Open |
|---|---|
| A flag of the `ztk` program | `main.zig` |
| Which commands exist, or their order at the start | `cmds.zig` |
| How an option is parsed, or its error message | `options.zig` |
| Which widget gets a click or a key | `dispatch.zig`, then `bind.zig` |
| Where a widget goes | `pack.zig`, `grid.zig`, `flex.zig`, or `place.zig` |
| What a CSS property does | `style.zig` |
| A window title, size, or state | `wm.zig`, then the backend |

## What to watch out for

- **A script can delete any widget.** Code that keeps a widget pointer across a script goes between `app.enter()` and `app.leave()`. The memory then stays valid, but the widget can be dead: check `w.alive()` after the script.
- **Keep no `ztcl.Value` and no string of the interpreter after a command returns.** Copy the bytes with the allocator of the app. The interpreter can move its memory (`compact.zig`).
- **Timers go in `loop.zig` only.** It has the one timer list, and `after`, `update`, `vwait`, and `tkwait`.
- **Platform code stays behind `platform/platform.zig`.** The core and the widgets import no backend.
- **A new file needs an area** in [tools/modmap.areas](../tools/modmap.areas). `zig run tools/modmap.zig` lists the files with none, and the imports that break a layer.

## Test it

```sh
zig build test                              # all unit tests
zig build test -Dtest-filter="button:"      # the tests with this text in the name
```

The compile of the tests needs several GB of memory. [AGENTS.md](../AGENTS.md) has the memory cap for Linux and the other test commands. A file has its tests in its own `test` blocks or in a file of [tests/](tests). The name of a test starts with the name of its subject, such as `button:`.

## Read more

- [docs/dev/architecture.md](../docs/dev/architecture.md): the areas, the rules of the layers, and the place of a new feature.
- [docs/dev/plan.md](../docs/dev/plan.md): the design and the decisions.
- [docs/dev/review.md](../docs/dev/review.md): the checklist for a change.
