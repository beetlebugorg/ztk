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

[`ztk::webview`](../commands/webview.md) has each option, subcommand, and error.

### The grant

A page can reach the network and the files of its origin, so the web view is a capability of the embedder. It is off by default. The `ztk` program turns it on with `--allow webview`. An embedder of the library sets `Options.webview` of the `App`. With no grant, `ztk::webview` gives an error with the code `ZTK WEBVIEW GRANT`.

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
| Headless | none | A box with the URL. The calls of the page do not run. |

The other platforms come in later releases. [`ztk::webview`](../commands/webview.md#platforms) has the state of each.
