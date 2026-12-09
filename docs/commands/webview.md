# `ztk::webview`

Makes a web view widget: a page of the web view of the system, with a bridge of calls and events between Tcl and the JavaScript of the page.

## Synopsis

```tcl
ztk::webview PATHNAME ?OPTION VALUE ...?
PATHNAME load URL
PATHNAME html TEXT ?BASEURL?
PATHNAME eval ?-command CMD? ?-errorcommand CMD? ?-timeout MS? SCRIPT
PATHNAME call ?-json? ?-command CMD? ?-errorcommand CMD? ?-timeout MS? FUNCTION ?ARG ...?
PATHNAME emit ?-json? EVENT ?DATA?
PATHNAME bind ?-json? NAME ?CMD?
PATHNAME on EVENT ?CMD?
PATHNAME back
PATHNAME forward
PATHNAME reload
PATHNAME stop
PATHNAME url
PATHNAME title
PATHNAME engine
PATHNAME cget OPTION
PATHNAME configure ?OPTION VALUE ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-url` | string | empty | The page to load when the widget maps for the first time, and at each later change. |
| `-html` | string | empty | The text of a page to show in place of `-url`. Its base URL is `about:blank`. |
| `-width` | screen distance | 400 | The requested width. |
| `-height` | screen distance | 300 | The requested height. |
| `-navigate` | command prefix | empty | Runs before each navigation of the main frame, with the URL appended. A false result blocks the navigation. An error blocks it and goes to `bgerror`. Empty allows each navigation. In Zig, Go, and Rust the callback gets the URL and cannot block it. |
| `-devtools` | boolean | 0 | 1 turns on the inspector of the engine, where the engine has one. |
| `-engine` | string | system | `system` uses the web view of the system. `chromium` asks for the Chromium engine, the package of `ztk get chromium`, with the grant `chromium` of the embedder (`ztk --allow chromium`). When Chromium cannot run, the widget uses the web view of the system, and `.w engine -reason` gives the reason. Read at the create of the widget. |
| `-background` | color | from the theme | The color of the box before the first frame of the page, and of the placeholder. |
| `-borderwidth`, `-relief`, `-cursor`, `-takefocus` | | `0`, `flat`, empty, `1` | As for other widgets. |
| `load URL` | subcommand | | Loads a page. |
| `html TEXT ?BASEURL?` | subcommand | `about:blank` | Shows the text as a page. Relative links of the page resolve against BASEURL. |
| `eval SCRIPT` | subcommand | | Runs the JavaScript text in the page and gives its completion value. A value that is a Promise is awaited. With `-command`, `eval` returns at once, and CMD runs later with the value appended. |
| `call FUNCTION ?ARG ...?` | subcommand | | Calls a function of the page, such as `app.update`, with the arguments, and gives its result as `eval` does. FUNCTION is a path of names from the global object, and `call` uses no `eval` of JavaScript. |
| `emit EVENT ?DATA?` | subcommand | empty | Calls each listener of the page that `ztk.on(EVENT, fn)` added, with DATA. |
| `bind NAME ?CMD?` | subcommand | | Sets the command that `ztk.call(NAME, ...)` of the page runs. The arguments of the call are appended to CMD. An empty CMD removes the name. With no CMD, gives the command of NAME. |
| `on EVENT ?CMD?` | subcommand | | Sets the command that `ztk.emit(EVENT, data)` of the page runs, with the data appended. An empty CMD removes it. |
| `back`, `forward`, `reload`, `stop` | subcommand | | Moves in the history, loads the page again, or stops the load. |
| `url` | subcommand | | Gives the URL of the page. |
| `title` | subcommand | | Gives the title of the page. |
| `engine` | subcommand | | Gives the name and the version of the web view, such as `webkitgtk 2.54.1`, `wkwebview 22625.1.29.11.27`, or `webview2 158.0.4370.61`, or `none` for the placeholder. |
| `engine -reason` | subcommand | | Gives the reason why Chromium does not run after `-engine chromium`, such as ``the Chromium engine is not installed: run `ztk get chromium` ``, or an empty string. |
| `-command CMD` | option of `eval` and `call` | | Runs with the value appended when the script ends. |
| `-errorcommand CMD` | option of `eval` and `call` | | Runs with the message of the JavaScript error appended. With no `-errorcommand`, the error goes to `bgerror`. |
| `-timeout MS` | option of `eval` and `call` | 10000 | The longest wait of a call with no `-command`. |
| `-json` | option of `call`, `emit`, and `bind` | | Each ARG of `call`, the DATA of `emit`, or the result of the CMD of `bind` is JSON text, in place of a string. |

### Values between Tcl and JavaScript

A value from the page to Tcl, such as an argument of `ztk.call` or the result of `eval`, becomes a Tcl value with the rules of `ztcl::json parse -null {}`:

| JavaScript | Tcl |
|---|---|
| object | a dict |
| array | a list |
| string | a string |
| number | an integer when it is a whole number that fits in 64 bits, else a double |
| `true`, `false` | `true`, `false` |
| `null`, `undefined` | an empty string |

A value from Tcl to the page is a JavaScript string. With `-json`, it is the JSON text, which `ztcl::json` makes:

```tcl
.w call -json app.show [ztcl::json object name [ztcl::json string Ada] age [ztcl::json number 36]]
```

### The object `ztk` of the page

The widget puts the object `ztk` in each page before the scripts of the page run:

| JavaScript | Description |
|---|---|
| `ztk.call(NAME, ...ARGS)` | Runs the command of `bind NAME` with the arguments. Gives a Promise with the result of the command. An error of the command rejects the Promise with an `Error`: its `message` is the message of Tcl, and its `code` is the `-errorcode`. A name with no command rejects with the code `ZTK WEBVIEW NONAME`. |
| `ztk.emit(EVENT, DATA)` | Runs the command of `on EVENT` with DATA. It gives no result. |
| `ztk.on(EVENT, FN)` | Adds FN as a listener of `emit EVENT`. |
| `ztk.off(EVENT, FN)` | Removes the listener. |

### Events

| Event | `%d` | When |
|---|---|---|
| `<<WebviewLoaded>>` | the URL | A page finished its load. |
| `<<WebviewTitle>>` | the title | The title of the page changed. |
| `<<WebviewNavigate>>` | the URL | The main frame moved to a new URL, after `-navigate` allowed it. |

## Return value

`ztk::webview` gives PATHNAME. `eval` and `call` with no `-command` give the value of the script. `url`, `title`, `engine`, and `bind NAME` give a string. Each other subcommand gives an empty string.

## Errors

| Error | `-errorcode` | When |
|---|---|---|
| `ztk::webview: the web view needs a grant of the embedder (ztk --allow webview)` | `ZTK WEBVIEW GRANT` | The embedder did not turn on the web view. |
| `ztk::webview: bad engine "X": must be system or chromium` | `ZTK WEBVIEW ENGINE` | A bad value of `-engine`. |
| `ztk::webview: no web view on this system (install webkit2gtk)` | `ZTK WEBVIEW UNAVAILABLE` | Linux with no WebKitGTK 4.1 or 4.0. Each platform has its own text. |
| `ztk::webview: no web view on this system (install the WebView2 Runtime)` | `ZTK WEBVIEW UNAVAILABLE` | Windows with no WebView2 Runtime. |
| the message of the JavaScript error | `ZTK WEBVIEW JS` | `eval` or `call` with no `-command`, and the script threw an error. |
| `ztk::webview: no answer from the page in MS ms` | `ZTK WEBVIEW TIMEOUT` | `eval` or `call` with no `-command` waited longer than `-timeout`. |
| `ztk::webview: the placeholder runs no JavaScript` | `ZTK WEBVIEW NOENGINE` | `eval` or `call` in the placeholder of the headless backend. |
| `ztk::webview: the widget was destroyed` | `ZTK WEBVIEW DESTROYED` | The widget was destroyed during a wait of `eval` or `call`. |
| `ztk::webview: bad JSON text "TEXT"` | `ZTK WEBVIEW JSON` | A value of `-json` is not JSON text. |
| `bad option "X": must be back, bind, call, cget, configure, emit, engine, eval, forward, html, load, on, reload, stop, title, or url` | `TCL LOOKUP SUBCOMMAND X` | An unknown subcommand. |

## Platforms

| Platform | Web view | Works |
|---|---|---|
| Linux | WebKitGTK 4.1 or 4.0, opened at run time | Yes, in the build of glibc. The page draws into the widget, so clips, scrolls, and stacking follow ztk. The static build of musl gives `ZTK WEBVIEW UNAVAILABLE`. |
| macOS | WKWebView, loaded at run time | Yes. The page draws into the widget, as on Linux, at the scale of the display. The inspector of `-devtools` is the Web Inspector of Safari (Develop menu), on macOS 13.3 and later. |
| iOS | WKWebView, loaded at run time | Yes. The page draws into the widget, as on macOS, at the scale of the screen. iOS has no way to make a touch or a key of the system, so a script in the page gets the input of the widget and makes the DOM events: a press, a release, and a click are mouse and pointer events with the type `mouse`, a drag that the page does not cancel scrolls the page as a finger does, and a key types into the field that has the focus. The page gets no touch events and no pinch. The soft keyboard shows while a field of the page has the focus, and its text goes into the field. The inspector of `-devtools` is the Web Inspector of Safari on the Mac, on iOS 16.4 and later. A bundled app needs `ztk bundle --allow webview`. |
| Windows | WebView2 (Edge), opened at run time | Yes, on Windows 10 1903 and later with the WebView2 Runtime. The page draws into the widget, as on Linux. |
| Android | `android.webkit.WebView`, in a window over the Tk surface | Yes, in an app of `ztk bundle --allow webview`. The page is in a window of its own at the place of the widget, cut to the part that the parents of the widget show, so it gets the touches, the gestures, and the soft keyboard of Android. A touch in the page gives it the keys, and a touch outside it or the focus of a widget of Tk gives them back. `ztk::snapshot` of the widget has no page. The bridge script runs first in a page of `-html`; in a page of `-url` it runs at the start and at the end of the load, so the scripts of the page can run before it. `engine` gives `android-webview`. |
| Web | an `<iframe>` over the canvas | Yes, with the grant `allow: ["webview"]` of `mount` in `web/ztk.js`. A page of `-html` is a sandboxed `srcdoc` with an opaque origin, and the bridge, `eval`, `call`, and `emit` work in it. A page of `-url` gets no bridge script, so `eval` and `call` wait until their time ends. The iframe is above the canvas, so it is cut to the part that the parents of the widget show, and it hides when the widget is not viewable. `-navigate` sees no request, `-devtools` has no effect (the inspector of the browser shows the iframe), `title` and `<<WebviewTitle>>` of a page of `-url` do not come, and a web view in a toplevel other than `.` draws under that toplevel. `engine` gives `iframe`. |
| Headless | a placeholder box with the URL | `load`, `html`, `url`, `bind`, and `on` work. `eval` and `call` give `ZTK WEBVIEW NOENGINE`. |
| Chromium | CEF, the package `chromium` of `ztk get`, with `-engine chromium` and the grant `chromium` | Linux with glibc: yes, offscreen with no display and no GPU, as for WebKitGTK. The sandbox of Chromium is off, because a download into the cache cannot have the `chrome-sandbox` of root; the pages run in the renderer processes of Chromium. `-devtools` has no effect yet, and a page of `-html` is a data URL with a `<base>` element for the base URL. macOS: yes, offscreen as on Linux, with the run loop of macOS; the subprocesses of Chromium are the `ztk` program, as on Linux, with no helper app. Windows: planned ([ztk#1871](https://github.com/beetlebugorg/ztk/issues/1871)); there the widget uses the web view of the system. `engine` gives `chromium VERSION`. |

## Example

```tcl
ztk::webview .w -width 320 -height 200 -html {
    <button onclick="ztk.call('add', 2, 3).then(r => ztk.emit('sum', r))">Add</button>
}
.w bind add {apply {{a b} {expr {$a + $b}}}}
.w on sum {apply {{n} {puts "sum: $n"}}}
pack .w -fill both -expand 1
.w url
```

## See also

- [Web view](../widgets/webview.md)
- [`ztk::terminal`](terminal.md): makes a terminal widget: a screen of cells on libghostty-vt that shows text from a script, the shell of ztcl, or a program on a pseudo terminal.
