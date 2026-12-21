# Put an app on the web

This guide puts an app that runs with the `ztk` program on a web page, from the first check to a page on a server. The example is the mock-up of the observe panel in `examples/observe-mock`: four files, a main script, two scripts that it sources, and a style sheet. The site of ztk runs it the same way on [the page of the live panel](observe-live.md).

The result is three parts:

- `observe.wasm`: the web build of ztk with the files of the app inside it.
- `ztk.js` and `webgpu.js`: the module of the page, which starts the app on a canvas.
- `fonts/`: the font files, which the page fetches at their first use.

`ztk bundle --target web` makes all three in one zip, with a page that starts the app (step 3). Step 4 is for a page of your own.

## Run the app on the desktop

```sh
ztk examples/observe-mock/main.tcl
```

The app must run there first. The web build has the same widgets, layout, and style sheets as the desktop, so a window that looks right on the desktop looks the same in a browser, with the fonts of ztk (Inter and JetBrains Mono).

## Change what the web build does not have

A page gives the app no file system, no channels, and no processes. The web build has the parts of Tcl that need none of them:

| The app uses | In the web build |
|---|---|
| `source`, `image create photo -file`, `ztk::style load` | Read the files of the app. Give `ztk::style load` the name of the file relative to the app, such as `app.css`. |
| `file` | `dirname`, `tail`, `join`, `split`, `extension`, `rootname`, and `exists` and `isfile` for the files of the app. No `normalize`, `readable`, or `mtime`. |
| `info script` | `//zipfs:/app/main.tcl` for the main script, so `[file dirname [info script]]` is the folder of the app. |
| `open`, `read`, `gets`, `eof`, `close` | Read the files of the app: `open` with the mode `r` or `rb`. No writes and no pipes. |
| `glob`, `pwd`, `cd`, `fconfigure`, `seek`, `flush` | Not there. |
| `exec`, `socket`, `env` | Not there. |
| `clock` | The time and the time zone of the page, as `Date.now()` and `Intl` give them. `clock format -timezone` has each IANA zone. |
| `after`, `vwait`, `tkwait`, dialogs | There. A wait needs a browser with the JavaScript Promise Integration ([Dialogs and waits](web.md#dialogs-and-waits)). |
| `argv`, `argc`, `argv0` | Set, with no arguments. |
| `tk_getOpenFile`, `tk_getSaveFile`, `tk_chooseDirectory` | The dialogs of the browser, with the capability `file` (`--allow file,channels` of `ztk bundle`). With no such capability, the error `the file dialogs need the file capability`. |
| A second `toplevel` | No canvas. The page shows only the window of `.`. |

`ztk bundle --target web --check main.tcl [files]` finds these in the scripts of an app, and runs the app headless for a few seconds with only what the web build has. It prints each finding with its file, its line, and the fix of this table:

| The app uses | In the web build | The fix |
|---|---|---|
| `open` of a file to write, `open |COMMAND` | An error: `open` reads the files of the app, with the mode `r` or `rb`. | Keep what the app writes in a variable, which the page can get with `app.eval`. Do the work of a pipe in the page. |
| `fconfigure`, `seek`, `tell`, `flush`, `chan`, and the other commands of channels | Not there: a channel has `read`, `gets`, `eof`, and `close`. | Read the file with `read`, and work on its text. `puts` goes to the page at once, with no `flush`. |
| `glob`, `pwd`, `cd` | Not there: the web build has no file system. | Name the files of the app in the script, and make their paths from `[file dirname [info script]]`. |
| `file normalize`, `file readable`, `file mtime`, and the other forms of `file` that read the disk | Not there: `file` has `dirname`, `tail`, `join`, `split`, `extension`, `rootname`, and `exists` and `isfile` for the files of the app. | Use `[file dirname [info script]]` for the folder of the app. |
| `exec`, `socket` | Not there: a page runs no process and opens no socket. | Do the work in the page, and give the result to the app with `app.eval`. |
| `env`, `$env(NAME)`, `::env` | Not there: a page has no environment. | Give each setting to the app with the option `script` of `mount`. |
| `tk_getOpenFile`, `tk_getSaveFile`, `tk_chooseDirectory` | With no capability `file`, the error `the file dialogs need the file capability`. | Give the app the capability `file`: `--allow file,channels` of `ztk bundle`, or `allow: ["file"]` of `mount`. |
| `toplevel` | No canvas: the page shows only the window of `.`. | Show the content in a frame of `.`, or in a dialog of ztk. |

An error of the run is a finding too, with its stack. The check exits with 1 when it finds something.

The observe mock-up needed one change. It found its folder with `file normalize`:

```tcl
set here [file dirname [info script]]
source [file join $here data.tcl]
source [file join $here charts.tcl]
```

It reads the colors of `app.css` with `open` and `read`, and that works on the web too: the file is in the bundle. Data that a desktop app reads from the network comes from the page: the page fetches it and gives it to the app through the option `script` of `mount` (step 4).

## Bundle the app

In the folder of the app:

```sh
cd examples/observe-mock
ztk bundle --target web -o observe.zip main.tcl data.tcl charts.tcl app.css
```

The first file is the main script. Name each file that the app reads: a file that is not on the line is not in the module. The files go into the module at `//zipfs:/app/`, read-only, with their paths relative to the folder of the command. `ztk bundle` first runs the check of step 2, and with a finding it writes no zip, unless you give `--force`.

The zip has the folder `observe/`:

```
observe/
  index.html
  main.js
  observe.wasm
  ztk.js
  webgpu.js
  fonts/
  README.txt
```

`index.html` is the launch page: the name and the icon of the app, a bar of the download of the `.wasm` file, and a page with the error and a button Try again when the load fails, in light and dark. `--description TEXT` gives the page its description, and the zip also has `manifest.webmanifest`. `--page FILE` puts your own page in place of `index.html`: it needs an element with the id `app`, and it loads `main.js`, which calls `window.ztkLaunch.load`, `done`, and `fail` when the page defines them.

`main.js` starts the app on the page. To give the app data, edit the call of `mount` in it, as in step 4. Add `--serve` to try the zip at once: ztk serves its folder on `127.0.0.1`, opens it in the browser, and prints the console of the page in the terminal, with the output of `puts` and each error of the script, until Ctrl-C.

The module of the observe mock-up is 4.7 MB, or 1.7 MB with `gzip -9`. A server that compresses `.wasm` files sends the smaller size.

`ztk bundle` uses the web build of ztk in the folder `web/` next to the `ztk` program. The release archives have it, at the version of the program, and so do Scoop, winget, and Homebrew. A `ztk` built from the source finds `zig-out/web` after `zig build wasm`. Else `ztk bundle` uses the [runtime](runtimes.md) `web` of the release, as for the other targets, and downloads it once. `--runner` gives another `ztk.wasm`. A module of another version can have no bundle slot, and `ztk bundle` then fails with `no bundle slot`.

## Write a page of your own

`--target wasm` writes the module alone:

```sh
ztk bundle --target wasm -o site/observe.wasm main.tcl data.tcl charts.tcl app.css
```

It makes the folder `site/`, and copies the folder `fonts/` of the web build to `site/fonts/`. Copy `ztk.js` and `webgpu.js` from the zip of step 3 next to the module. A page that loads them from npm installs the package `@beetlebug/ztk` at the version of the `ztk` program (`ztk version` prints it).

Then write `site/index.html`. The folder `site/` has:

```
site/
  index.html
  observe.wasm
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

await mount(document.getElementById("app"), {
  wasm: "observe.wasm",
  size: "fill",
  log: (text) => console.log(text),
});
</script>
</body>
</html>
```

To give the app data from the page, add the option `script`, such as ``script: `set ::user {${name}}` ``. `mount` loads the module, runs the text of `script`, and then starts the app. So the variables of `script` are there when `main.tcl` runs. Text in braces must have balanced braces. For other text, quote it as a Tcl word first.

`size: "fill"` gives the window the size of the element, and the app follows a resize of the page. `log` gets the output of `puts` and the error messages: with no `log`, they go to the console of the browser. The other options of `mount` are in [mount](web.md#mount).

The fonts come from `fonts/` next to the module. When the page and the module are in different folders, give the folder with the option `fonts`, such as `fonts: "/static/ztk-fonts/"`.

## Serve it and check it

A browser runs a module only from a server, so a page from `file://` does not work. Unzip the zip of step 3 and serve its folder, or serve `site/` of step 4:

```sh
unzip observe.zip
python3 -m http.server --bind 127.0.0.1 --directory observe 8000
```

Open `http://127.0.0.1:8000/index.html`. The panel fills the window. When the page stays empty, the console of the browser has the error of the script.

On a real server, send `.wasm` files with the type `application/wasm`. A browser compiles the module while it downloads only with that type.

## Limits of the web build

- One window, `.`, on one canvas. The menus of a menu bar draw inside the window.
- No file system, channels, processes, sockets, or environment. The app reads only its own files.
- `clock`, `ztk::clock get`, and `time` use the clock of the page, and `clock format` the time zone of the page.
- `vwait`, `tkwait`, and the dialogs need the JavaScript Promise Integration. A browser with no JSPI ends a wait with an error.
- The clipboard is local to the app. A drop of files and text from the desktop works ([Drag and drop](drag-and-drop.md)).
- Images in JPEG, WebP, AVIF, and HEIF are decoded by the page before the script starts, up to 64 MiB of pixels in all.

[On the web](web.md) has the other parts of the API of the page: a layer over a page, the frame loop, the renderers, and the npm package.
