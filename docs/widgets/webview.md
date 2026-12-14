# Web view

## `ztk::webview`

`ztk::webview` shows a page in the web view of the system. The app gets no browser engine of its own: the widget opens the web view of the platform at run time, so the size of the `ztk` program stays the same. The page and Tcl send calls and events to each other through the object `ztk` of the page.

```tcl
ztk::webview .w -width 360 -height 220 -html {
    <h3 id="out">Ready</h3>
    <button onclick="ztk.call('greet', 'Ada').then(t => out.textContent = t)">Greet</button>
    <script>ztk.on('clock', t => out.textContent = t)</script>
}
.w bind greet {apply {{name} {return "Hello, $name"}}}
pack .w -fill both -expand 1
after 1000 {.w emit clock [clock format [clock seconds] -format %T]}
```

[`ztk::webview`](../reference/ztk-webview.tcl) has each option, subcommand, and error.

The same view in the other languages of ztk ([the Zig API](../zig-api.md)). The native API loads pages, moves in the history, and sends events to the page; the calls of the page to the app are in Tcl.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
ztk::webview .w -width 360 -height 220
pack .w -fill both -expand 1
.w load https://example.org/
```

<!-- tab: Zig -->

```zig
const w = try ztk.Webview.create(&ui, ui.root(), .{ .width = 360, .height = 220 });
try w.pack(.{ .fill = .both, .expand = true });
try w.load(.{ .url = "https://example.org/" });
```

<!-- tab: Go -->

```go
w, _ := ztk.NewWebview(ztk.Root(), ztk.WebviewOptions{Width: ztk.Ptr(360), Height: ztk.Ptr(220)})
w.Pack(ztk.Pack{})
w.Load(ztk.WebviewPage{Url: ztk.Ptr("https://example.org/")})
```

<!-- tab: Rust -->

```rust
let w = ztk.webview(&ztk.root(), WebviewOptions { width: Some(360), height: Some(220), ..Default::default() })?;
w.w.pack(Pack::default())?;
w.load(&WebviewPage { url: Some("https://example.org/".into()), ..Default::default() })?;
```

<!-- end tabs -->

### The grant

A page can reach the network and the files of its origin, so the web view is a capability of the embedder. It is off by default. The `ztk` program turns it on with `--allow webview`. An embedder of the library turns it on with `webview` of the options of the app: `Options.webview` of `App` and of `ztk.Ui` in Zig, `Options.Webview` in Go, `Options { webview: true, .. }` in Rust, and `ztk_allow_webview` in C. With no grant, `ztk::webview` gives an error with the code `ZTK WEBVIEW GRANT`.

The bridge works on each page that the widget shows. A page of another site can call each name of `bind`. Keep the commands of `bind` to the work of the page, and use `-navigate` to keep the view on the sites of the app:

```tcl
proc only_mine {url} {
    expr {[string match https://app.example.com/* $url] || [string match about:* $url]}
}
.w configure -navigate only_mine
```

### Calls from the page to Tcl

`ztk.call(NAME, ...ARGS)` runs the command of `.w bind NAME CMD` with each argument as a Tcl value, and gives a Promise. The Promise resolves with the result of the command, and rejects with an `Error` when the command fails. The `code` of the `Error` is the `-errorcode` of Tcl.

```javascript
try {
    const rows = await ztk.call('query', 'select * from notes', 10);
} catch (e) {
    console.log(e.message, e.code);
}
```

`ztk.emit(EVENT, DATA)` runs the command of `.w on EVENT CMD` and gives no result.

### Calls from Tcl to the page

| Tcl | The page |
|---|---|
| `.w eval {document.title}` | Gives the completion value of the script, and waits for a Promise. |
| `.w call app.render $rows` | Calls `app.render(rows)` with no `eval` of JavaScript, so a page with a strict Content Security Policy runs it. |
| `.w emit tick 42` | Calls each listener of `ztk.on('tick', fn)` with `"42"`. |

With no `-command`, `eval` and `call` wait for the answer and run the events of the app in the wait, as `vwait` does. With `-command`, they return at once and run the command with the value later.

### Values

Each value from the page is a Tcl value with the rules of `ztcl::json parse -null {}`: an object is a dict, an array a list, `true` and `false` the strings `true` and `false`, and `null` an empty string. Each value from Tcl is a string, or JSON text with `-json`:

```tcl
package require ztcl::json
.w bind -json stats {apply {{} {
    ztcl::json object count [ztcl::json number 3] names [ztcl::json array [ztcl::json string a] [ztcl::json string b]]
}}}
```

### The engines

| Platform | Web view | How the page shows |
|---|---|---|
| Linux | WebKitGTK 4.1 or 4.0 | WebKit draws the page offscreen on a thread of its own, and the widget draws its pixels. A clip, a scroll, and the stacking of the widgets apply to the page as to other widgets. |
| Windows | WebView2 | The page draws into a visual of Windows.UI.Composition that no window shows, and Windows.Graphics.Capture gives its frames to the widget when the page changes. A clip, a scroll, and the stacking apply as on Linux. |
| Headless | none | A box with the URL. The calls of the page do not run. |
| Linux and macOS, with `-engine chromium` | Chromium 156 (CEF), the package of `ztk get chromium` | Chromium draws the page offscreen, with no display and no GPU, and the widget draws its pixels, as for WebKitGTK. The app needs the grant `chromium` (`ztk --allow chromium`). |

`-engine webkit` asks for WebKit: the web view of the system on Linux, macOS, and iOS. On Windows, Android, and the web, the widget uses the web view of the system, and `.w engine -reason` gives the reason. The browser example uses `-engine webkit` by default.

With Chromium, the widget draws the open list of a `<select>` over the page, and the pointer takes the shape that the page asks for: a hand over a link, a text cursor over text. A `-cursor` of the widget comes first.

With Chromium, `.w traffic on` sends `<<WebviewRequest>>` at the end of each request of the page, with a dict of its URL, type, status, MIME type, bytes, and times:

```tcl
ztk::webview .w -engine chromium
.w traffic on
bind .w <<WebviewRequest>> {puts [dict get %d status]\t[dict get %d url]}
.w load https://example.com/
```

`.w devtools call` sends a method of the [Chrome DevTools Protocol](https://chromedevtools.github.io/devtools-protocol/) and gives its result as a dict, and `.w devtools on` runs a script at each event of a domain, such as the console of the page or a screenshot of the full page:

```tcl
.w devtools on Runtime.consoleAPICalled {apply {{p} {puts [dict get $p type]}}}
.w devtools call Runtime.enable
set png [dict get [.w devtools call Page.captureScreenshot {{"format": "png"}}] data]
```

`.w cookies get ?URL?` gives the cookies of the web view as a list of dicts, and `.w cookies set NAME VALUE -url URL` and `.w cookies delete NAME -url URL` change them.

With `-downloads FOLDER`, a download of the page goes into FOLDER, and `<<WebviewDownload>>` gives its progress; with no folder, each download of the page stops.

`-request` answers each request of the page from Tcl: the command can block it, send it to another URL, add headers, or give the response itself:

```tcl
proc answer {r} {
    switch -glob -- [dict get $r url] {
        *://ads.* {return {block 1}}
        app://* {return [list mime text/html body [readPage [dict get $r url]]]}
    }
    return {headers {X-App 1}}
}
ztk::webview .w -engine chromium -request answer
```

The other platforms come in later releases. [`ztk::webview`](../reference/ztk-webview.tcl) has the state of each.

The frame of an engine that draws offscreen has the size of the widget in device pixels, so a page on a Retina screen gets a `devicePixelRatio` of 2. On macOS, iOS, and the headless backend the frame has a texture of its own, up to 8192 pixels on a side, and a new frame of Chromium uploads only the part of the page that changed. The other backends hold the frame in the image page of the atlas, at most 1020 pixels on a side, so a larger widget there gets a frame at a smaller scale.

### Speed

The view is made at the first paint of the widget, so a web view that never shows costs no engine. A call goes through the message channel of the engine, and no timer polls it. These are the times of `tests/webview/bench.tcl` on Linux, with WebKitGTK 2.54.1 in a headless Weston, on an Intel Core i7-6700K (2026-12-08):

| Measure | Time |
|---|---|
| `ztk.call` of the page, a round trip of 10 bytes | 0.51 ms |
| `ztk.call` of the page, a round trip of 1 MB | 74 ms |
| `.w eval` of a small script, with its value | 0.68 ms |
| `.w call` of a small function, with its value | 0.63 ms |
| `.w call` with 1 MB in and out | 84 ms |
| The create to the first frame | 420 ms to 730 ms |
| The create to `<<WebviewLoaded>>` | 1000 ms |

On Windows, with WebView2 158.0.4370.61 and the Windows backend, on an Intel Core i7-1165G7 (2026-12-09): a round trip of `ztk.call` is 0.30 ms with 10 bytes and 55 ms with 1 MB, `.w eval` and `.w call` are 0.31 ms, `.w call` with 1 MB in and out is 73 ms, the first frame comes 230 ms after the create, and `<<WebviewLoaded>>` 360 ms after it. A page that changes at each frame of animation gives the widget 35 to 50 frames a second at 1020 by 765 pixels.

The same measure with `-engine chromium` (Chromium 156, CEF 156.0.34, on the headless backend of ztk with no display, on the Intel Core i7-6700K of the Linux measure, 2026-12-09):

| Measure | Time |
|---|---|
| `ztk.call` of the page, a round trip of 10 bytes | 0.26 ms |
| `ztk.call` of the page, a round trip of 1 MB | 50 ms |
| `.w eval` of a small script, with its value | 0.24 ms |
| `.w call` of a small function, with its value | 0.34 ms |
| `.w call` with 1 MB in and out | 54 ms |
| The create to the first frame | 53 ms |
| The create to `<<WebviewLoaded>>` | 158 ms |

The package `chromium` plays VP8, VP9, AV1, the audio of WebM, Vorbis, FLAC, and MP3. For H.264 and AAC, the video of many MP4 files, install `chromium-codecs` (`ztk get chromium-codecs`): `-engine chromium` then uses it, and `.w engine` ends with `codecs`. When a page asks for H.264, H.265, or AAC and the engine does not play it, the widget sends `<<WebviewCodecs>>` with the media type, once for each type and page, so an app can offer the package. H.265 plays only with a decoder of the hardware of the system. The first Chromium view of a program also starts Chromium itself. `tests/webview-chromium.sh` runs the contract and the input tests with Chromium.

Run the measure again with `sh tests/webview.sh zig-out/bin/ztk tests/webview/bench.tcl`. The times of Windows come from the Windows backend: `zig-out/bin/ztk.exe --clock real --allow webview tests/webview/bench.tcl`. The headless backend of Windows waits for a tick of the timer (15.6 ms) at each round trip.
