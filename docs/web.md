# On the web

ztk runs the same Tk scripts in a browser. Each example on the [landing page](https://beetlebug.org/ztk/) runs live, and the [playground](https://beetlebug.org/ztk/play/index.html) lets you edit a script.

`zig build wasm` builds ztk for the browser into `zig-out/web`. The build has `ztk.wasm`, the page module `ztk.js`, the folder `fonts/`, the playground `index.html`, and the examples. `ztk.wasm` has the interpreter (ztcl), the widgets, the layout, the style sheets, and the CPU renderer.

The fonts are files, so the module is 1.2 MB smaller, and a page fetches a font only when a text needs it:

- Inter comes before the script starts. It is a variable font, so each weight, also bold, comes from the one file.
- The monospace font (JetBrains Mono) comes at its first use. In a browser with the JavaScript Promise Integration (JSPI), the module waits while the page fetches the file, so a text never draws with another font and never moves when the font comes.
- With no JSPI, and with the option `loop: false`, the page fetches both fonts before the start.

Serve the folder `fonts/` next to `ztk.wasm`, or give its URL with the option `fonts`. `ztk.js` gives the module the clock, the size, the scale, the color scheme, and the input, and draws each frame with WebGPU (`webgpu.js`), WebGL 2, or the CPU renderer.

## Install from npm

The package [`@beetlebug/ztk`](https://www.npmjs.com/package/@beetlebug/ztk) has `ztk.wasm`, `ztk.js`, and the TypeScript types. It works with a bundler, in a plain page from a CDN, and with Vite.

```sh
npm install @beetlebug/ztk
```

```js
import * as ztk from "@beetlebug/ztk";

const app = await ztk.mount(document.getElementById("app"), {
  script: "button .b -text Hello -command {set clicked 1}; pack .b -padx 8 -pady 8",
  theme: "auto",
  size: "fill",
});
app.eval(".b configure -text Bye");
app.destroy();
```

With no build step, import `https://cdn.jsdelivr.net/npm/@beetlebug/ztk@VERSION/ztk.js`. The module loads `ztk.wasm` from its own folder. With the Vite dev server, add `optimizeDeps: { exclude: ["@beetlebug/ztk"] }` to `vite.config.js`, so that `ztk.wasm` stays next to `ztk.js`.

## mount

`mount(el, options)` adds a canvas to `el` (or uses `el` when it is a canvas), runs the script, draws the first frame, and returns the app. A script error destroys the app and rejects with the error text.

| Option | Description |
|---|---|
| `script` | Tcl text with Tk commands. |
| `files` | Files by name for `ztk::style load`. |
| `allow` | `["file"]`: the script gets `open`, `file`, and `glob` on the files in memory of the page ([Files](#files)). With no `allow`, it has none of them. `["thread"]`: the [threads](#threads) of ztcl. `["web:websocket"]`: [`ztcl::websocket`](#websocket) on the WebSocket of the page. `["web:gamepad"]`: `web::gamepad::` of ztcl on the Gamepad API of the page, as the example `gamepad` of the playground uses. |
| `storage` | The key of the saved files of `tk appdata` and `tk documents` in IndexedDB. The default is the path of the page. `false`: no save. When the read of the saved files takes more than 1 s on the clock of the page, the app starts with no saved files and saves no file. Chrome with `--virtual-time-budget`, as a screenshot tool runs it, does not wait for IndexedDB. |
| `theme` | `"auto"` (the color scheme of the page), `"light"`, or `"dark"`. |
| `size` | `"auto"`: the size of the element at the start, and then the size that the toplevel computes. `"fill"`: the window follows the size of the element through a `ResizeObserver`. `[width, height]`: a fixed logical size. |
| `renderer` | `"auto"`, `"webgl2"`, `"cpu"`, or `"webgpu"`. `"auto"` selects WebGPU when the browser gives an adapter, else WebGL 2, else the CPU renderer. With `"auto"`, a blank first WebGPU frame, a GPU error, or a lost device with no new device makes the app render with WebGL 2 on a new canvas in the place of the old one. Read `app.canvas` again after the first frame. A forced renderer that the browser does not have rejects. |
| `scale` | The device pixels in one logical pixel. The default is `devicePixelRatio`. |
| `transparent` | `true`: the canvas has alpha, so the page under it shows where the toplevel has a clear background. The script gives the toplevel that background with the style `:root { background: transparent; }`. With `pointer-events: none` on `app.canvas`, the clicks go to the page under it, as in [A layer over a page](#a-layer-over-a-page). The default is `false`, an opaque canvas. |
| `module`, `wasm` | A compiled module, or the URL of `ztk.wasm`. |
| `fonts` | The URL of the folder of the font files. The default is `fonts/` next to `ztk.wasm`. |
| `log` | Gets the text of `puts` and the error messages. |
| `computeLimit`, `memLimit` | The compute units and the bytes of each eval and of each frame ([Limits](#limits)). The default is no limit. |

The output of `puts` goes to the Output panel under the preview in the playground, to the `log` function of `mount` or `start` in a page of your own, and to `console.log` of the browser when the page gives no `log` option.

The app has `eval(script)`, `evalAsync(script)`, `call(...)`, `callAsync(...)`, and `tcl` ([Call Tcl commands from JavaScript](#call-tcl-commands-from-javascript)), `addFile(name, text)`, `saved`, `resize(width, height)`, `setTheme(theme)`, `destroy()`, `frame(ms)`, `frameAsync(ms)`, `waiting`, `canvas`, `renderer`, and `tree` (the hidden elements with ARIA roles). `picture(path)` gives the PNG of [`ztk::snapshot`](commands/snapshot.md) of a widget as a `Uint8Array`, and `widgets(path)` gives the rows of [`ztk::tree`](commands/tree.md) as objects with `path`, `class`, `x`, `y`, `width`, `height`, and `mapped`. Both come from ztk, so they are the same with each renderer and on the desktop. `snapshot()` gives the pixels of the canvas as a data URL. `zoom(s)` shows the window at `s` CSS pixels for each logical pixel and draws it at the scale `s * devicePixelRatio`, so a page can show a large window in a small place and keep each line sharp; a CSS transform would scale the pixels and blur them. `zoom()` gives the zoom. `destroy` stops the frame loop, removes the event listeners and the elements of the app, and frees the renderer.

## Call Tcl commands from JavaScript

`app.tcl` has each command of Tcl and Tk as a method, and `app.call(NAME, ...)` calls a command by its name:

```js
const app = await ztk.mount(el);
app.tcl.package.require("Tk");
app.tcl.label(".foo", "-text", "Hello World");
app.tcl.pack(".foo");
app.call(".foo", "configure", "-text", "a [b] $c");
```

`app.tcl.NAME(...)` runs `NAME`, and `app.tcl.NAME.SUB(...)` runs `NAME SUB`. A name that is not a JavaScript name goes in brackets: `app.tcl["ttk::button"](".b")`. The command runs at the global level.

Each argument is one word of the command, and no argument is script text. A value with spaces, brackets, braces, `$`, or a line feed goes to the command as it is.

A command that takes a script still runs its argument, as in Tcl. Such commands are `eval`, `uplevel`, `after`, and `bind`, and the options such as `-command`. Give them a function in place of a text with a value from a user in it.

| Argument | Description |
|---|---|
| A string, a number, a bigint, or a boolean | One word with its text. |
| An array | A Tcl list. An item can be an array or a function. |
| A function | A [callback](#callbacks). |

Another value, such as `null` or an object, throws a `TypeError`. A call gives the result of the command as a string. An error of the command throws a `TclError` with the `message`, the `code` (`-errorcode`), and the `info` (`-errorinfo`).

### Callbacks

A function becomes a Tcl command with a new name, and the option gets that name:

```js
app.tcl.button(".b", "-text", "Close", "-command", () => app.destroy());
app.tcl.bind(".b", "<Motion>", [(x, y) => console.log(x, y), "%x", "%y"]);
```

The function gets its arguments as strings. Its result is the result of the command: an array is a list, and `undefined`, `null`, or an object, such as the promise of an `async` function, is an empty string. An error of the function is the error of the command.

An array that starts with a function gives the function more arguments. Each item is a value and is not parsed as code. In `bind`, `-validatecommand`, `-invalidcommand`, the `-command` of a `spinbox` and of `ztk::tray`, and the `-create` of a text window, the fields such as `%x` are replaced in each item. Write `%%` for one `%` there. A value that can have a `%` is safer in the function itself: `() => f(value)`.

`after` takes the arguments of a function in both forms:

```js
app.tcl.after(100, [f, value]);
app.tcl.after(100, f, value);
```

The other commands that join their words, such as `eval` and `uplevel`, read the words after the function as code. Give them one array: `app.tcl.eval([f, value])`.

An array that starts with a text, such as `["mycommand", value]`, is a Tcl list. `bind` replaces the fields in its text and then runs the text, as in Tk. Use a function when a value comes from a user.

A function has one command, also when several calls give it. The command belongs to the first widget that each call names before the function, such as `.b` above. When all those widgets are destroyed, the command is deleted. With no such widget, as in `app.tcl.after(100, f)`, the command stays until the app ends or `rename` deletes it. So a loop of timers uses one function, and does not make a new one each time. A call that fails keeps none of its new functions.

### Commands that wait

`tkwait`, `vwait`, `tk_messageBox`, `tk_dialog`, `tk_chooseColor`, `tk_getOpenFile`, `tk_getSaveFile`, and `tk_chooseDirectory` give a promise of their result:

```js
await app.tcl.tkwait("window", ".foo");
const answer = await app.tcl.tk_messageBox("-message", "Save the file?", "-type", "yesno");
```

`app.callAsync(NAME, ...)` calls any command in this way. Use it for a proc that waits. In a browser with no JSPI ([Dialogs and waits](#dialogs-and-waits)), the promise rejects with an error that names JSPI. One call of an app can wait at a time: a second one rejects while the first one waits. In a callback, the call starts after the command that called the function ends.

## Limits

`computeLimit` and `memLimit` of `mount` and `start` set the compute units and the bytes of each eval and of each frame. Each call counts down from the limit again. A page that shows code that it did not write, such as a box where a reader types a script, sets them, so a loop with no end stops with an error.

## Screen readers

ztk keeps one hidden element of the page for each widget, over its place in the canvas, so a screen reader of a browser reads the app. The elements have the roles, the states, and the properties of [WAI-ARIA 1.2](https://www.w3.org/TR/wai-aria-1.2/). `app.tree` is the top element. An element stays while its widget lives, and `destroy` removes all of them.

| Widget | Element |
|---|---|
| A button, a check button, a radio button, `ttk::toggleswitch` | The role `button`, `checkbox`, `radio`, or `switch`, with `aria-checked` |
| An entry, a text, a terminal | An `<input>` or a `<textarea>` with the text, the caret, and the selection of the widget. An entry with `-show` is a password field with one dot for each character. |
| A spinbox, a combobox | An `<input>` with the role `spinbutton` or `combobox`, and the open list of a combobox as a `listbox` |
| A scale, a scrollbar, a progress bar | The role `slider`, `scrollbar`, or `progressbar`, with the value and the range. An indeterminate bar has no value. |
| A listbox, a tree, a notebook | The role `listbox`, `tree`, or `tablist`, with the rows in view and the active row, or the tabs, as `option`, `treeitem`, or `tab`. The page of the current tab has the role `tabpanel`. |
| A menu bar, a posted menu | The role `menubar` or `menu`, with its entries |
| A toplevel | The role `dialog`, with its title |
| A label | Its text |
| A canvas | The role `img` when it has a name from [`ztk::accessible`](commands/accessible.md) |

The focus of the page follows the focus of ztk: the element of the widget with the focus has the keyboard, and for a canvas or a frame a hidden text area has it. A change of the focus in ztk takes the focus from no other part of the page. A screen reader can press a button, choose a row, a tab, or a menu entry, and give a widget the focus.

Tab goes through the app as through the rest of the page. It comes in at the first widget, and Shift-Tab at the last one. From the last widget of the main window, Tab goes to the next element of the page. Tab stays in a dialog with a grab, in another toplevel, and in a widget with a binding of its own for Tab, such as a text, which types a tab. Shift-Tab leaves a text.

A long text gives at most 200 lines and 32,768 characters around the insert cursor.

## The playground and shared code

The playground runs the selected example when the page opens. A link with `#code=` (the Copy link button of a live snippet) puts its code in the editor and does not run it. The reader presses Run to run it. A shared link runs in an instance with no saved files, with a compute limit of 100,000,000 units and a memory limit of 256 MiB. The query options for the tests act only on a loopback host (`127.0.0.1`, `localhost`, or `::1`).

## Interp: Tcl with no canvas

`Interp.create(wasm, options)` runs `ztk.wasm` with no canvas, for a page that runs Tcl on its own elements, such as the search panel of a docs site. The window `.` exists and does not show. `eval(script)` and `runEvents()` give `{ ok, result, output }`, and `close()` ends the timers and the listeners.

| Option | Description |
|---|---|
| `allow` | `["dom"]` adds the command [`dom`](https://beetlebug.org/ztcl/dom/) of ztcl, and `"dom-html"` lets `dom html` set HTML. With no `allow`, the command `dom` does not exist. `"web:websocket"` adds [`ztcl::websocket`](#websocket). No other grant exists. |
| `domRoot` | The element of the handle 0 of `dom`. The default is `document.body`. |
| `ztcl` | The module `ztcl.mjs`, for its class `DomHost`, which checks each call of `dom`. The default is the file `ztcl.mjs` next to `ztk.js`, which `zig build wasm` installs from the pinned ztcl. |
| `computeLimit`, `memLimit` | The compute units of each eval and of each frame of the timers, and the bytes of the interpreter. The default is no limit. |
| `domComputeLimit` | The compute units of the script of each event of `dom on`. The default is 1,000,000. |
| `onOutput`, `onEvents` | Get the text of `puts`, and the result of each run of the events of `dom on` and of the timers. |
| `dark`, `scale` | The color scheme and the device pixels in one logical pixel, for `ztk::snapshot`. |
| `fonts` | As for `mount`. |

`create` gives the module the regular font, which the app needs, and `loadFonts()` gives it the monospace font too. [`ztk::snapshot`](commands/snapshot.md) draws a widget as a PNG in base64. `setDark(on)` sets the color scheme. `interp.module` is the compiled module: a live window of the same page is `mount` or `start` with the option `module`, so the page compiles `ztk.wasm` one time.

## A layer over a page

A ztk app can draw over the whole page, as a layer, while the page stays usable. The canvas covers the viewport, has alpha, and lets the clicks through:

```js
const layer = document.createElement("div");
layer.style.cssText = "position:fixed;inset:0;pointer-events:none;z-index:10;";
document.body.append(layer);
const app = await ztk.mount(layer, {
  size: "fill",
  transparent: true,
  script: `
    ztk::style add {:root, Canvas { background: transparent; }}
    canvas .c -highlightthickness 0 -bd 0
    pack .c -fill both -expand 1
    .c create oval 20 20 120 120 -fill #ffcc66 -outline {}
  `,
});
app.canvas.style.pointerEvents = "none";
```

The text and the links of the page show where the app draws nothing, and they take the clicks. A part of the app that must take a click can get it from the page: a `click` listener on `document` compares the point with a box that the script gives (`app.eval`), and calls the script.

## Layers

The canvas of the app shows the window of ".". Each other window draws on a layer: a canvas of its own in a fixed element over the page, above the content of the page. These windows are:

- each toplevel other than ".", such as a dialog,
- a posted menu and its cascades,
- the list of a `ttk::combobox`,
- a tooltip of `ztk::tooltip`.

A layer is not cut by the element that holds the app. So a dialog that is larger than a small app shows in full, and a menu at the bottom edge of the app opens below it. The canvas of "." stays in its element.

- The place of a layer is the place of the element of the app plus the place of the window. A toplevel goes in the middle of its master (`wm transient`), or of ".", or at the place of `wm geometry +X+Y` in the coordinates of ".". `winfo rootx` and `winfo rooty` give that place.
- A layer stays inside the viewport of the browser. It moves with the app when the page scrolls or changes size.
- The pointer, a touch, and the wheel over a layer go to its window. The keys go to the widget with the focus. A grab works as on a desktop: while a dialog has the grab, a click on the app invokes no command.
- A press on the page outside the app and its layers closes a posted menu and the list of a combobox.
- The layer of a toplevel goes away when the toplevel is withdrawn or destroyed.

A layer draws with the CPU renderer of ztk into a 2D canvas, at the pixel ratio of the canvas of the app.

## The frame loop

A page with no change calls no code of ztk. After each frame, `ztk.js` asks the module when it needs the next one: at the next display frame while a change, an animation, or a game loop goes on, after the time of the next `after` timer, or only at the next input. Each input of the page (the pointer, the keys, a resize, `eval`) wakes the loop at once. A page that calls `frame()` itself (`loop: false`) keeps its own times.

## Dialogs and waits

A page cannot block in a `vwait` or a `tkwait`, so ztk suspends the module in a wait with the JavaScript Promise Integration (JSPI) of WebAssembly. The frame loop of `mount` and `start` calls `frameAsync`, and `mount` runs the script with `evalAsync`. In a wait, ztk draws a frame at each animation frame of the page and gets the input as at other times, and `waiting` is true. When the wait ends, the script goes on, and the promise of `evalAsync` resolves when the script ends. So `tk_messageBox` gives the name of its button, as on a desktop, in a binding and at the top of the script.

Each dialog of ztk is a toplevel of the class `Dialog` with the grab, on a layer of the page (see [Layers](#layers)). It goes in the middle of its parent window, with its title at its top. Return invokes the button with the focus, Escape cancels, and Tab and Shift-Tab move the focus among the buttons of the dialog. A pointer and a touch work as on the other widgets. `eval` and `frame` cannot suspend: a wait in them, or in a browser with no JSPI (`WebAssembly.Suspending`), ends with the error `can't wait for variable ... would wait forever`, and the dialog goes away.

| Command | In a browser |
|---|---|
| `tk_messageBox` | A dialog on a layer. It gives the name of the button. |
| `tk_dialog` | A dialog on a layer. It gives the number of the button. |
| `tk_chooseColor` | A dialog on a layer with the swatches, the sliders, and the hex field. |
| `tk_getOpenFile` | The file box of ztk on a layer, on the files in memory. The places are Documents (`/documents`, the first folder with no `-initialdir`), From device (`/picked`), and Downloads (`/downloads`) when they exist, and Computer (`/`). The button **From device…** opens the file picker of the browser, with the patterns of `-filetypes`, and the dialog gives the path of a copy in `/picked`. A cancel of the picker shows the box again. With no capability `file`, the error `the file dialogs need the file capability`. |
| `tk_getSaveFile` | The same box. Save gives a path in the folder of the box, as `/documents/NAME`. The button **Save to device…** opens `showSaveFilePicker` where the browser has it (Chromium), with the name and its extension, and the dialog gives a path in `/downloads`. The close of the file writes the file of the save dialog of the browser, or downloads it in a browser with no such dialog. A cancel of the box gives an empty string. |
| `tk_chooseDirectory` | The picker of a folder of the browser. It gives the path of a copy in `/picked`, with the files and the folders in it. Only in `evalAsync` and `frameAsync`. |

`start(canvas, options)` is the API under `mount`. The playground and the landing page use it.

## Files

A browser gives a module no file system, so the script has a root folder in memory. With the option `allow: ["file"]`, or `--allow file,channels` of `ztk bundle`, `open`, `file`, `glob`, and `cd` work in it as in a root folder of a desktop: the script sees `/`, and `..` stays below it. The bytes count in the memory limit of the interpreter.

| Folder | What it has |
|---|---|
| `/appdata` | `tk appdata`. The page saves each change in IndexedDB, under the key of the option `storage`, and puts the saved files back at the next start, before the script runs. |
| `/documents` | `tk documents`, the first place of the file box. The page saves it as `/appdata`, so a file that `tk_getSaveFile` saves there lists in `tk_getOpenFile` after a load of the page again. |
| `/picked` | The files that the reader picks with **From device…** of `tk_getOpenFile`, and the folders of `tk_chooseDirectory`. |
| `/downloads` | The paths of **Save to device…** of `tk_getSaveFile`. When the script closes a file that it wrote there, the page writes the file of the save dialog, or downloads it. |

A script tells the pick of a file of the device from a file in memory by the folder of the path: `/picked` and `/downloads` are files of the device, and the other paths stay in the page. The playground gives its scripts the capability `file`, so its examples have the files in memory and the dialogs.

The time of a file is the time of its last change, from the clock of the page. `app.saved` is a promise of the end of the saves of the changes so far. `tests/web-files.sh` checks the capability, the save and the load of `/appdata`, a save to `/documents` in the file box that lists in the open box after a load of the page again, the device buttons with the picker of a file, a download, and a save dialog, and the picker of a folder, in a headless Chromium. `examples/web-notepad` opens, edits, and saves a text file.

## Threads

With the option `allow: ["thread"]`, or `--allow thread` of `ztk bundle`, the script has `thread::*` and `tpool::*` of ztcl, and `package present Thread` gives 2.8.11. Each thread is a Web Worker with its own interpreter and its own memory, and it has no Tk. The workers run `ztcl-thread-worker.mjs` with `ztcl-async.wasm`, the two files next to `ztk.js`. The option `threads` of `mount` gives another folder for them.

```tcl
set t [thread::create {proc sq {x} {expr {$x * $x}}; thread::wait}]
thread::send -async $t {sq 7} ::r
vwait ::r
```

The main interpreter stays on the main thread of the page, so no command can wait for another thread. A script of a thread for the main interpreter runs when its message comes, also in a `vwait`. These commands work:

- `thread::create`, `thread::create -isolation interp`, `thread::send -async`, `thread::broadcast`, `thread::id`, `thread::names`, `thread::exists`, `thread::preserve`, and `thread::release`.
- `thread::wait` in a thread.
- `tpool::create`, `tpool::post`, `tpool::get` of a done job, `tpool::names`, `tpool::preserve`, and `tpool::release`.

The commands that wait give an error that names the limit, for example `thread::send without -async needs a cross-origin isolated page (COOP and COEP headers)`. `thread::join`, `thread::cancel`, `tpool::wait`, `tsv`, and the mutexes and conditions do the same. `thread::create -isolation process` and `-isolation vm` give `thread::create -isolation process: the WebAssembly build has only the level interp`. Only the main interpreter makes threads and pools. A thread gets the compute limit and the memory limit of `mount`. `tests/web-threads.sh` checks the commands in a headless Chromium.

## WebSocket

With the option `allow: ["web:websocket"]`, the script has [`ztcl::websocket`](https://beetlebug.org/ztcl/modules/websocket/) on the `WebSocket` of the page, with no `package require`. The browser does the handshake, the frames, and TLS, so a `wss://` URL works. `connect` gives the token at once, in the state `connecting`, and `send` keeps each message until the connection opens. `recv` cannot wait in a page, so the script takes its messages with `-onmessage`, and each message runs in the event loop of ztk:

```tcl
proc got {tok type data} { .log insert end "$type: $data\n" }
set c [ztcl::websocket connect wss://example.org/chat -onmessage got]
ztcl::websocket send $c hello
```

The grant loads `ztcl-web.mjs` and `webidl-table.mjs`, the two files next to `ztk.js`, which call only the members of the `WebSocket` interface. With no grant, `ztcl::websocket` and `web::` do not exist.

## Drag and drop

A drag of `ztk::dnd drag` goes to the drop targets of the app, by mouse and by touch. When a widget is a drop target, the canvas accepts files and text from the desktop and from other pages. A dropped file is in memory at a path such as `//zipfs:/drop/1/notes.txt`, and `ztk::dnd read` gives its bytes. A drag out of the page is not available. [Drag and drop](drag-and-drop.md#in-a-browser) has the details and the limits.

## The zoom of the window

`wm attributes . -zoom 2` makes the content of the window twice as large, as on a [phone](platforms/phones.md#the-screen). The canvas keeps its size on the page and its count of pixels. The size of the window in logical pixels divides by the factor, and the scene draws at the scale of the page times the factor, so the content stays sharp. A click, a tap, and the hidden elements with ARIA roles follow the zoom.

`ztk::game view . -fit letterbox` uses this zoom. With `size: "fill"`, as in the page of `ztk bundle --target web`, a game fills its element at each size of the page, such as after a turn of a phone ([The fit](game-loop.md#the-fit)).

The size of the element, a fixed size, and `resize(width, height)` are the size of the window at a zoom of 1. `zoom(s)` of the app is the zoom of the page: it changes the size of the canvas, and the two zooms multiply.

## HiDPI and the color scheme

The backing store of the canvas is the scene in device pixels, and the CSS size of the canvas is the scene in CSS pixels. A change of `devicePixelRatio` gives the module a new scale, and the next frame is sharp at that scale. With `theme: "auto"`, a change of `prefers-color-scheme` changes the scheme of the app. A change of `prefers-reduced-motion` turns the animations off or on.

## The renderers

| Renderer | How it draws |
|---|---|
| `webgpu` | WGSL shaders with the formulas of the CPU renderer. The canvas is `display-p3` on a wide-gamut screen. After a device loss, the renderer makes its pipeline again. |
| `webgl2` | One instanced draw of the quads of the scene. The shaders have the formulas of the CPU renderer. |
| `cpu` | `ztk.wasm` draws each frame to an RGBA image with `src/render/cpu.zig` (`ztk_cpu`, `ztk_image`), and a 2D context shows the image. |

`tests/web.sh` compares the WebGPU, WebGL 2, and 2D canvas images with the CPU image of the same script.

## One file with the app inside

`ztk bundle --target wasm` writes a copy of `ztk.wasm` with the app inside, so a page ships one file and no Tcl source:

```sh
ztk bundle --target wasm -o app.wasm main.tcl lib/data.tcl app.css
```

The first file is the main script. ztk uses the web build in `web/` next to the `ztk` program, which the release archives have, or `zig-out/web/` of `zig build wasm` for a `ztk` built from the source. Else it uses the [runtime](runtimes.md) `web`, and downloads it as the other runtimes: `ztk runtime install web` does it once. `--runner` gives another `ztk.wasm`. [Put an app on the web](web-port.md) has each step, with an example app. ztk also writes the folder `fonts/` next to the output file: serve it with the module. The files of the app are at `//zipfs:/app/`, read-only, so `source lib/data.tcl`, `[file dirname [info script]]`, and `ztk::style load app.css` find them. With no capability `file`, `file` has the path forms (`dirname`, `tail`, `join`, `split`, `extension`, `rootname`) and `exists` and `isfile` for the files of the app, and `source` reads only the files of the app. With `--allow file,channels`, the app has the [files](#files) of the page too.

The page decodes the JPEG, WebP, AVIF, and HEIF files of the app before the script starts, up to 64 MiB of pixels in all, so `image create photo -file` reads them at once in each browser, also with no JSPI. A page that calls `start` and then `bundle()` itself calls `await app.prepareImages()` before it runs the script.

`mount` starts the app when the module has one. The option `script` then runs first, so a page can give the app its data:

```js
import { mount } from "./ztk.js";
await mount(document.getElementById("status"), {
  wasm: "app.wasm",
  script: `set ::rows {${rows}}`,
});
```

`tests/web-bundle.sh` checks that an app of a bundle draws the same frame as the same script through `mount`.
## Native commands of a Zig package

A Zig package that depends on ztk builds its own `ztk.wasm` with its native commands inside. The commands use the same `*ztcl.Interp` API as the [native commands of a program](embedding.md#run-a-script), in the same module, and no Tcl text crosses to the page. The root of the module of the commands has one function, which `ztk_init` calls after the App starts and before the first script:

```zig
const std = @import("std");
const ztcl = @import("ztcl");

pub fn register(it: *ztcl.Interp) !void {
    try it.register("demo::twice", cmdTwice);
}

fn cmdTwice(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return it.wrongArgs("demo::twice n");
    const n = try it.int(argv[1]);
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "{d}", .{n * 2}) };
}
```

The `build.zig` of the package makes the module with the `ztcl` of the web build, and installs `ztk.wasm`, `ztk.js`, `webgpu.js`, and `fonts/` into `zig-out/web/`:

```zig
const ztk = @import("ztk");

pub fn build(b: *std.Build) void {
    const dep = b.dependency("ztk", .{});
    const web = ztk.webBase(dep.builder, .{});
    const ext = b.createModule(.{
        .root_source_file = b.path("src/demo.zig"),
        .target = web.target,
        .optimize = web.optimize,
        .imports = &.{.{ .name = "ztcl", .module = web.ztcl }},
    });
    const wasm = ztk.webWasm(b, web, .{ .extensions = ext });
    b.getInstallStep().dependOn(ztk.installWeb(b, web, wasm, "web"));
}
```

`ztk bundle --target wasm --runner zig-out/web/ztk.wasm` puts an app into that module. The commands get no capability: a command that reads a file needs the capability of the page, as `open` does. With no extensions module, `webWasm` gives the same file as `zig build wasm`. [`examples/web-extension/`](../examples/web-extension/) is the complete package, and `tests/web-extension.sh` checks it.

## The clock

`clock` has the time of the page, with the precision of `performance.now()`, and `clock format` gives the local time in the time zone of the page. `-timezone` has each zone of the IANA data of the build, such as `:Europe/Berlin`. `mount` gives the module the time and the zone before the app starts. A page that runs the module with its own loader calls `ztk_time_origin(performance.timeOrigin)` and `ztk_zone` with the name of the zone before `ztk_init`; with no call, the app has no `clock`, as a script of the ztcl library.

## Measure a script

`time SCRIPT ?COUNT?` gives the mean time of an iteration, as in Tcl, on the clock of the page (`performance.now()`), so its precision is that of the browser: often 0.1 ms, or 5 microseconds on a page that is isolated from other origins. The web build has no `clock` command, since the page gives the module no date. `ztk::clock get` gives the time of the frame in milliseconds.

## The size of the build

`ztk.wasm` is 11.9 MB: 4.2 MB with `gzip -9` and 3.1 MB with brotli at level 11 (2026-12-27, Zig 0.17.0). It builds in ReleaseSmall with LTO, and its fonts are files that the page fetches. The pixel loops of the CPU renderer stay in ReleaseFast. The tool `wasm-pack` of ztcl then writes the numbers of the code in their shortest form, which takes 0.46 MB off the file and changes no instruction. `tools/wasm-size.tcl report` prints the sizes of a build, and `tools/web-bench.mjs` times its frames.

`zig build wasm-split` builds the same module in parts, into `zig-out/web-split`: a smaller `ztk.wasm`, and `parts/terminal-HASH.wasm` with `ztk::terminal` and `ztcl::vt`. The page fetches the part at its first use, so a page with no terminal downloads less:

| File | Bytes | `gzip -9` | brotli 11 |
|---|---|---|---|
| `ztk.wasm`, one file | 11,695,273 | 4,133,671 | 3,086,139 |
| `ztk.wasm`, in parts | 11,022,363 | 3,912,984 | 2,919,955 |
| `parts/terminal-HASH.wasm` | 742,747 | 233,011 | 189,444 |

Measured on 2026-12-26 with Zig 0.17.0 on Linux x86_64.

- `ztk bundle --target web --split` takes the module in parts from the [runtime](runtimes.md) `web`, after `ztk runtime install web`, and its zip has the folder `parts/`. Serve this folder next to the module. With no `--split`, the zip has the one file. `ztk bundle --target wasm` always writes one file.
- With JSPI, a command that needs the part waits for it. A synchronous `eval` of the page cannot wait: before the part is there, `ztk::terminal` and `package require ztcl::vt` give an error of Tcl. Use `evalAsync`.
- With no JSPI, and with `loop: false`, the page fetches each part before the start. An `Interp` takes the parts with `await interp.loadParts()`.
- When the file does not come, the command gives an error of Tcl, and the next use tries again.
- The hash in the name of a part keeps an old file of a cache away from a new module. It is no proof of the content, and the page does not check it. When you check the SHA-256 of `ztk.wasm`, check the files of `parts/` too: their code runs with the same rights.
- The page looks for `parts/` next to the module of the option `wasm`. A page that gives only the option `module` looks next to `ztk.js`, so give both options when the module is in another place.

`tests/web-split.sh` compares the two forms in Chromium and Firefox. It was not run in Safari.

In the `build.zig` of a package, `ztk.webSplit(b, web, .{ .extensions = ext })` gives the folder of the module in parts (`-Dsplit` of `examples/web-extension`).

A build with `-Ddrop` leaves out the features that a page does not use ([Strip a program](https://github.com/beetlebugorg/ztcl/blob/main/docs/strip.md)).

## Build it yourself

```sh
zig build wasm
python3 -m http.server --bind 127.0.0.1 --directory zig-out/web 8000
```

Then open `http://127.0.0.1:8000/index.html`.
