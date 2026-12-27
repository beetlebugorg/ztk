# Tk in a child interpreter

The plan for `load {} Tk child`: each child interpreter gets its own Tk, with its own main window, widgets, bindings, and option database, as in Tk. A safe child gets the subset of `safe.tcl`. The tests are the 15 tests of `unixEmbed.test` with a child, and `safe.test`.

## Where the state of an app lives now

- **`App` (`src/app.zig`)** has the state of one Tk app. `App.of(it)` reads it from `it.user`, so each command finds its app through its interpreter. `App` holds:
  - the widgets by path and `root`;
  - the binding table, the virtual events, focus, grab, and the dispatch state;
  - the option database, the fonts of `font create`, and the clipboard store;
  - the wm state of `.`, the list of the other toplevels (`tops`), and the platform window of each;
  - the timers of `after` (`loop.Loop`) and the queue of `event generate -when`;
  - the style set, the font faces, the glyph atlas, and the render thread.
- **The backend (`Platform`)** is one per process. `main.zig` makes it, `App.init` takes it in `Options.platform`, and `pass` polls it for the events of every window.
- **The event loop** is `App.doOneEvent`. It polls the backend, sends each event to the toplevel of its window (`topOfWindow`), runs the timers of its own loop, the `fileevent` handlers, and the messages of other threads, and then waits on the backend.
- **The shared headless display** (`platform/hdisplay.zig`) connects the apps of several processes: names, selections, `send`, and `winfo interps`.
- **`load {} Tk INTERP`** (`src/tkload.zig`) reads the `argv` of the child for `-help` and `-name`, and `childapp.zig` makes the app of the child on the hub. A safe child gets Tk only through `safe::loadTk` (`library/tk.tcl`).

Each piece of state is already in `App`, and no global holds a widget. A second app is therefore a second `App`, with nothing new in each widget.

## The design

1. **A hub of the apps of the process.** One `Hub` holds the backend, the list of the apps, and the shared display. `App.init` registers an app, and `App.deinit` removes it.
   - The first app owns the hub, as `main.zig` makes it now.
   - `pass` polls the backend once and sends each event to the app that owns its window: each app looks in its own `topOfWindow`.
   - Then `pass` runs the timers, the queued events, and the idle handlers of each app.
   - `doOneEvent` waits for the earliest timer of all the apps.
   - With one app, everything is as now.
2. **The app of a child.** `load {} Tk child` makes an `App` for the interpreter of the child, with the backend of the hub, and runs the Tk library in it.
   - The child gets its own `.` with its own platform window. With `-use`, it is a guest and has none: see "A guest in the picture of its host".
   - Its name comes from `-name` in its `argv`, or the name of the interpreter, and goes into `winfo interps` and `send`.
   - The other options of its `argv` (`-use`, `-geometry`, `-visual`, `-colormap`) are read as `wish` reads them.
3. **One event loop for all.** `vwait`, `update`, and `tkwait` in any interpreter run the loop of the hub, so a timer of the parent runs during a `vwait` of the child, as Tcl has one event loop for each thread.
4. **The end of a child.**
   - `interp delete child` destroys the windows of its app and removes the app from the hub. The Destroy bindings run first.
   - `destroy .` in the child ends its app only. The parent goes on.
5. **The ids of windows.** `winfo id` is unique in the process. `toplevel -use ID` and `embed.zig` look for the container in every app of the hub, so a child can embed its `.` or a toplevel in a container of the parent.
6. **A safe child.** `safe::loadTk` loads Tk with the commands of Tk that `safe.tcl` keeps. The other commands are hidden, as `safe.tcl` hides them. A safe child gets no `wm` and no `send`, and its `.` is embedded (`-use`) when the parent gives a container.

## The rules for each PR

1. **Capabilities.** A child app never has more capabilities than its parent. It has no clipboard, file dialogs, `send`, or tray unless the parent has them, and a safe child gets only what `safe::loadTk` allows.
2. **Limits.** The memory and compute limits of the child interpreter cover its app too. A child that hits a limit cannot crash the parent or the hub.
3. **The end.** `interp delete` of the child destroys its app and its windows with no leak, and a test checks it.

## The order of the work

Each step is one PR. Before each PR, the full Tk suite must lose no test that passed.

1. **The hub, with one app.** Done (ztk#2089). Move the backend and the loop into the hub. There is no change in behavior.
2. **`load {} Tk child`.** Done, with step 3. Each child has its own `App` and `.`, and the events and timers of every app run in one loop. `interp delete` tears the app down. Tests: `winfo interps`, `send` to a child, and the `-name` of a child.
3. **Embedding between apps.** Done: each test of `unixEmbed.test` with a child passes. `-use` finds a container in another app. Tests: the 15 tests of `unixEmbed.test` with a child.
4. **Safe Tk.** Done: safe.test passes but safe-1.2, which needs the hidden commands of a safe interpreter of Tcl; a safe child of ztcl has no such commands at all. `safe::loadTk` and the hidden commands. Tests: `safe.test`.
5. **Embedding between processes** Done (`src/xembed.zig`). on the shared headless display. Tests: the 13 tests of `unixEmbed.test` with `dobg`.

## A guest in the picture of its host

A child whose `argv` has `-use ID`, with a container of another app of the hub, is a **guest** (`src/guest.zig`). Its `.` has a `platform.Window` with `guest` set, and no window of the system.

- **Paint.** `App.paintNode` of the host calls `guest.paint` at the container. The guest adds its quads to the scene of the host, inside the clip of the container. An error in the paint of a guest is a background error of the guest, and the host goes on.
- **Frames.** `requestFrame` of a guest asks the host for a frame. Before the host paints, `guest.frames` runs the style and the layout of each guest that asked.
- **Input.** `guest.input` gives the pointer, the wheel, the fingers, and the keys to the guest under the pointer or with the focus, in its own coordinates. A press that a guest took stays with it until the last button is up.
- **Calls to the platform.** `Window.onHost` gives the window of the system and the place in it. The cursor, the box of the text input, and the screen readers use it. A guest cannot set the title or the size of the window of its host.
- **Menus and lists.** A guest posts no window of the system. Its menus and the lists of its comboboxes show inside its container.
- **The page of glyphs and images** is the one of the host, because one scene has one page. Each app has its own number in the keys (`Atlas.owner`), so an app never gets an image of another one.
- **Memory.** The scene, the frame, and the page belong to the host, and a paint adds to them with `Builder.gpa`. The pictures of the widgets (`record.zig`) belong to the guest: `Builder.record_gpa`. A paint function that uses `app.gpa` for the scene takes the memory of the wrong app.
- **Snapshots.** `ztk::snapshot` in a guest draws the guest alone, so it has no pixel of the host.
- **Screen readers** see the widgets of a guest below its container. `a11y.idFor` puts the number of the guest in each id, because both apps have a `.`.

A guest counts its compute and its memory for its own interpreter, but its glyphs and images are in the page of the host.

## Risks

- **The render thread and the atlas are per app**, except those of a guest. A second app with a window doubles them. The plan shares the font faces of the hub. Each app keeps its own atlas until a profile shows the cost.
- **Callbacks of one app run while another app is in a call.** `App.enter` and `leave` stay per app. The hub runs the handlers of one app at a time.
- **Embedders that make an `App` by hand** (libztk, the web build, the tests) keep working with a hub of one app, which `App.init` makes when none is given.
