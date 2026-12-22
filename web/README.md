# web: ztk in a browser page

This folder is the JavaScript side of ztk in a browser. ztk itself compiles to `ztk.wasm`. The files here load it, pass it the mouse and the keyboard, and draw its frames on a canvas.

| File | What it does |
|---|---|
| `ztk.js` | Loads `ztk.wasm` and runs an app. `mount` is the function that a page calls. |
| `webgpu.js` | Draws a frame with WebGPU. The WebGL 2 and the CPU drawing are in `ztk.js`. |
| `index.html` | The playground: an editor beside a live window. |
| `download.js`, `ztcl-build.js` | The button "Download your app" of the playground, which makes a native program in the page. |

The other side of the border is `src/web.zig`. It has the functions that the page calls, and their names start with `ztk_`.

## How it works

Follow a click on a button:

1. `mount` makes a canvas in the element of the page and calls `start`. `start` loads the module and the fonts, picks a renderer, and adds the listeners of the canvas.
2. The browser sends `pointerdown`. The listener calls `ztk_pointer` with the place and `ztk_button` with the button. `src/web.zig` puts both in the queue of the headless backend, as a unit test does.
3. Each call into the module that can bring work also wakes the frame loop. The loop asks the browser for the next animation frame.
4. In that frame, `ztk_frame_async` runs the binding of the button and makes the new list of shapes in the memory of the module.
5. `draw` gives the list to the renderer. `updateA11y` updates the hidden elements that a screen reader reads.
6. `plan` asks `ztk_next_ms` when the next frame is due. With no change and no timer, the loop stops until the next input.

A dialog, a posted menu, the list of a combobox, and a tooltip are canvases of their own above the page, so they can extend past the canvas of the app.

## Where to look

| To change | Open |
|---|---|
| The options that a page gives | `mount` in `ztk.js`, with the comment above it, and `start` |
| Mouse, touch, or keys | The listeners in `start`, and `ztk_pointer`, `ztk_key` in `src/web.zig` |
| How a shape looks | `webgpu.js`, the shaders of `webgl2` in `ztk.js`, and `src/render/` |
| The cursor of the mouse | The list of CSS names in `ztk.js` |
| What a script can reach, such as files or the page | The option `allow` in `mount`, and `webGrants`, in `ztk.js` |
| Running Tcl with no window, also in Node.js | The class `Interp` in `ztk.js` |
| The playground | `index.html` |
| The page of an app from `ztk bundle --target web` | `src/bundle/launch.html`, in another folder |

## What to watch out for

- **A shape has one formula in several places.** The CPU renderer, `webgpu.js`, and the WebGL 2 shaders must give the same pixels. Change all of them.
- **Some layouts are numbers in both languages.** `MESH_BYTES` is the size of a vertex in `src/render/meshgpu.zig`, and the cursor names follow the order of `src/platform/platform.zig`.
- **The set `quiet` keeps the page idle.** A function of the module that a frame calls must be in this set in `ztk.js`. Without that, each frame asks for another one and the page never rests. `tests/web-quiet.mjs` checks it.
- **A script can wait only with JSPI.** `vwait` and dialogs stop the module with the JavaScript Promise Integration of the browser. In a browser without it, such a wait ends with an error when no timer can end it.
- **An app has no file, network, or page access by default.** The page gives each one in the option `allow`. Keep it off for a new feature too.
- **`zig build wasm` copies this whole folder into `zig-out/web`, this page too.** A new file here can reach the site.
- **A new module that `ztk.js` imports has more lists.** Look at `.paths` in `build.zig.zon`, `installWeb` in `build.zig`, `npm/build.mjs`, and `webZip` in `src/bundle.zig`.

## How to test it

```sh
zig build
zig build wasm
node tests/web-quiet.mjs
node tests/web-dom.mjs zig-out/web/ztk.js
tests/web.sh
```

`tests/web.sh` needs a headless Chromium. The other `tests/web-*` scripts each test one subject, such as `web-files.sh` or `web-pixels.sh`. To look at the playground, serve the folder and open the address in a browser:

```sh
zig-out/bin/ztk --headless --allow socket,event tools/serve.tcl 8000 zig-out/web
```

The page style of the playground comes from the docs site, so the page looks plainer here.

## Read more

- [On the web](https://beetlebug.org/ztk/web/) and [Put an app on the web](https://beetlebug.org/ztk/web-port/).
- [Snapshots and debugging in the web build](../docs/dev/web-snapshot.md).
- [The npm package](../docs/dev/npm.md).
