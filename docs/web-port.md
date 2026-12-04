# Put an app on the web

This guide puts an app that runs with the `ztk` program on a web page, from the first check to a page on a server. The example is the mock-up of the observe panel in `examples/observe-mock`: four files, a main script, two scripts that it sources, and a style sheet. The site of ztk runs it the same way on [the page of the live panel](observe-live.md).

The result is three parts:

- `observe.wasm`: the web build of ztk with the files of the app inside it.
- `ztk.js` and `webgpu.js`: the module of the page, which starts the app on a canvas.
- `fonts/`: the font files, which the page fetches at their first use.

`ztk bundle --target web -o Name.zip main.tcl [files]` does steps 4 and 5 in one command, after the check of step 2. It writes a zip with the folder `Name/`: the module, a page, a `main.js` that starts the app, `ztk.js`, `webgpu.js`, `fonts/`, and a README. Serve that folder as in step 6. To give the app data, edit the call of `mount` in `main.js`. With a finding of the check it writes no zip, unless you give `--force`. Add `--serve` to try the zip at once: ztk serves its folder on `127.0.0.1`, opens it in the browser, and prints the console of the page in the terminal, with the output of `puts` and each error of the script, until Ctrl-C.

## 1. Run the app on the desktop

```sh
ztk examples/observe-mock/main.tcl
```

The app must run there first. The web build has the same widgets, layout, and style sheets as the desktop, so a window that looks right on the desktop looks the same in a browser, with the fonts of ztk (Inter and JetBrains Mono).

## 2. Change what the web build does not have

A page gives the app no file system, no channels, and no processes. The web build has the parts of Tcl that need none of them:

| The app uses | In the web build |
|---|---|
| `source`, `image create photo -file`, `ztk::style load` | Read the files of the app. Give `ztk::style load` the name of the file relative to the app, such as `app.css`. |
| `file` | `dirname`, `tail`, `join`, `split`, `extension`, `rootname`, and `exists` and `isfile` for the files of the app. No `normalize`, `readable`, or `mtime`. |
| `info script` | `//zipfs:/app/main.tcl` for the main script, so `[file dirname [info script]]` is the folder of the app. |
| `open`, `read` of a file, `glob`, `pwd`, `cd` | Not there. |
| `exec`, `socket`, `env` | Not there. |
| `clock seconds`, `clock format` | The error `the embedder gave no clock`. `ztk::clock get` gives the time of the frame in milliseconds. |
| `after`, `vwait`, `tkwait`, dialogs | There. A wait needs a browser with the JavaScript Promise Integration ([Dialogs and waits](web.md#dialogs-and-waits)). |
| `argv`, `argc`, `argv0` | Set, with no arguments. |
| `tk_getOpenFile`, `tk_getSaveFile` | The error `the file dialogs need the file capability`. |
| A second `toplevel` | No canvas. The page shows only the window of `.`. |

`ztk bundle --target web --check main.tcl [files]` finds these in the scripts of an app, and runs the app headless for a few seconds with only what the web build has. It prints each finding with its file, its line, and the fix of this table:

| The app uses | In the web build | The fix |
|---|---|---|
| `open`, `read`, `gets` | Not there: the web build has no channels. | Read the file in the page and give its text to the app with the option `script` of `mount` (step 5). Keep `open` for the desktop behind `[info exists ::VAR]`. |
| `glob`, `pwd`, `cd` | Not there: the web build has no file system. | Name the files of the app in the script, and make their paths from `[file dirname [info script]]`. |
| `file normalize`, `file readable`, `file mtime`, and the other forms of `file` that read the disk | Not there: `file` has `dirname`, `tail`, `join`, `split`, `extension`, `rootname`, and `exists` and `isfile` for the files of the app. | Use `[file dirname [info script]]` for the folder of the app. |
| `exec`, `socket` | Not there: a page runs no process and opens no socket. | Do the work in the page, and give the result to the app with `app.eval`. |
| `env`, `$env(NAME)`, `::env` | Not there: a page has no environment. | Give each setting to the app with the option `script` of `mount`. |
| `clock seconds`, `clock milliseconds`, `clock microseconds`, `clock clicks` | The error `the embedder gave no clock`. | Use `ztk::clock get` for the time of the frame, or give the date with the option `script` of `mount`. |
| `tk_getOpenFile`, `tk_getSaveFile`, `tk_chooseDirectory` | The error `the file dialogs need the file capability`. | Take a file from a drop of the desktop (`<<Drop>>`), or from a file input of the page. |
| `toplevel` | No canvas: the page shows only the window of `.`. | Show the content in a frame of `.`, or in a dialog of ztk. |

An error of the run is a finding too, with its stack. The run has no page, so the variables that a page gives with the option `script` are not set: in the observe mock-up below, the `open` behind `[info exists ::app_css]` is a finding of the run. The check exits with 1 when it finds something.

The observe mock-up needed two changes. It found its folder with `file normalize`:

```tcl
set here [file dirname [info script]]
source [file join $here data.tcl]
source [file join $here charts.tcl]
```

It read the colors of `app.css` with `open`. On the web the page reads the file and gives its text to the app in a variable, and the desktop keeps the old path:

```tcl
if {[info exists ::app_css]} {
    set css $::app_css
} else {
    set f [open [file join $::here app.css]]
    set css [read $f]
    close $f
}
```

Data that a desktop app reads from a file or from the network comes the same way: the page fetches it and gives it to the app through the option `script` of `mount` (step 5).

## 3. Get `ztk.wasm`

`ztk bundle` puts the app into a copy of the web build, `ztk.wasm`. The release archives of the `ztk` program have no `ztk.wasm`. Take it from one of these:

- The npm package of the same version: `npm install @beetlebug/ztk`, then `node_modules/@beetlebug/ztk/ztk.wasm`. From 1.0.0-beta.9 the package also has `fonts/` next to it.
- A build from the source: `zig build wasm` writes `zig-out/web/ztk.wasm` and `zig-out/web/fonts/`.

Use the `ztk.wasm` of the version of your `ztk` program. A module of another version can have no bundle slot, and `ztk bundle` then fails with `no bundle slot`.

## 4. Bundle the app

```sh
mkdir -p site
cd examples/observe-mock
ztk bundle --target wasm --runner ../../zig-out/web/ztk.wasm \
    -o ../../site/observe.wasm main.tcl data.tcl charts.tcl app.css
```

The folder of `-o` must exist. The first file is the main script. Name each file that the app reads: a file that is not on the line is not in the module. The files go into the module at `//zipfs:/app/`, read-only, with their paths relative to the folder of the command. `ztk bundle` also copies the folder `fonts/` from next to the runner to next to the output file.

The module of the observe mock-up is 4.7 MB, or 1.7 MB with `gzip -9`. A server that compresses `.wasm` files sends the smaller size.

## 5. Write the page

Copy `ztk.js` and `webgpu.js` from the folder of the runner (`zig-out/web/` or the npm package) next to the module, and the style sheet, which the page reads for `::app_css`. Then the folder `site/` has:

```
site/
  index.html
  observe.wasm
  app.css
  ztk.js
  webgpu.js
  fonts/
```

`index.html`:

```html
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Observe</title>
<style>html, body, #app { margin: 0; width: 100%; height: 100%; }</style>
</head>
<body>
<div id="app"></div>
<script type="module">
import { mount } from "./ztk.js";

const css = await (await fetch("app.css")).text();
await mount(document.getElementById("app"), {
  wasm: "observe.wasm",
  size: "fill",
  script: `set ::app_css {${css}}`,
  log: (text) => console.log(text),
});
</script>
</body>
</html>
```

`mount` loads the module, runs the text of `script`, and then starts the app. So the variables of `script` are there when `main.tcl` runs. Text in braces must have balanced braces: a style sheet has them. For other text, quote it as a Tcl word first.

`size: "fill"` gives the window the size of the element, and the app follows a resize of the page. `log` gets the output of `puts` and the error messages: with no `log`, they go to the console of the browser. The other options of `mount` are in [mount](web.md#mount).

The fonts come from `fonts/` next to the module. When the page and the module are in different folders, give the folder with the option `fonts`, such as `fonts: "/static/ztk-fonts/"`.

## 6. Serve it and check it

A browser runs a module only from a server, so a page from `file://` does not work:

```sh
python3 -m http.server --bind 127.0.0.1 --directory site 8000
```

Open `http://127.0.0.1:8000/index.html`. The panel fills the window. When the page stays empty, the console of the browser has the error of the script.

On a real server, send `.wasm` files with the type `application/wasm`. A browser compiles the module while it downloads only with that type.

## Limits of the web build

- One window, `.`, on one canvas. The menus of a menu bar draw inside the window.
- No file system, channels, processes, sockets, or environment. The app reads only its own files.
- No date: `clock` gives no time. `ztk::clock get` and `time` use the clock of the page.
- `vwait`, `tkwait`, and the dialogs need the JavaScript Promise Integration. A browser with no JSPI ends a wait with an error.
- The clipboard is local to the app. A drop of files and text from the desktop works ([Drag and drop](drag-and-drop.md)).
- Images in JPEG, WebP, AVIF, and HEIF are decoded by the page before the script starts, up to 64 MiB of pixels in all.

[On the web](web.md) has the other parts of the API of the page: a layer over a page, the frame loop, the renderers, and the npm package.
