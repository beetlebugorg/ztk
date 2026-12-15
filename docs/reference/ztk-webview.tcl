# The reference of the widget ztk::webview. The format is the format of
# ztcl (docs/dev/reference-format.md in the ztcl repository).

command ztk::webview {
    area widgets
    kind widget
    since 1.0.0-beta.16
    flags {--allow webview}
    synopsis {ztk::webview PATHNAME ?OPTION VALUE ...?}
    summary {Makes a web view widget: a page of the web view of the system, with a bridge of calls and events between Tcl and the JavaScript of the page.}
    description {
        Makes a web view with the name PATHNAME and the options of the call, and makes the command PATHNAME for the widget commands below. The widget needs the grant `webview` of the embedder (`ztk --allow webview`). The widget opens the web view of the platform at run time, so the size of the `ztk` program stays the same.

        The guide page [Web view](widgets/webview/) shows the widget in use. [`ztk::terminal`](commands/terminal/) makes a terminal widget.

        The page draws into the widget, so clips, scrolls, and stacking follow ztk. Tcl and the page send calls and events to each other through the object `ztk` of the page.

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

        ### The object ztk of the page

        The widget puts the object `ztk` in each page before the scripts of the page run:

        | JavaScript | Description |
        |---|---|
        | `ztk.call(NAME, ...ARGS)` | Runs the command of `bind NAME` with the arguments. Gives a Promise with the result of the command. An error of the command rejects the Promise with an `Error`: its `message` is the message of Tcl, and its `code` is the `-errorcode`. A name with no command rejects with the code `ZTK WEBVIEW NONAME`. |
        | `ztk.emit(EVENT, DATA)` | Runs the command of `on EVENT` with DATA. It gives no result. |
        | `ztk.on(EVENT, FN)` | Adds FN as a listener of `emit EVENT`. |
        | `ztk.off(EVENT, FN)` | Removes the listener. |

        ### Platforms

        | Platform | Web view | Works |
        |---|---|---|
        | Linux | WebKitGTK 4.1 or 4.0, opened at run time | Yes, in the build of glibc. The static build of musl gives `ZTK WEBVIEW UNAVAILABLE`. |
        | macOS | WKWebView, loaded at run time | Yes. The page draws into the widget, as on Linux, at the scale of the display. The inspector of `-devtools` is the Web Inspector of Safari (Develop menu), on macOS 13.3 and later. |
        | iOS | WKWebView, loaded at run time | Yes. The page draws into the widget, as on macOS, at the scale of the screen. iOS has no way to make a touch or a key of the system, so a script in the page gets the input of the widget and makes the DOM events: a press, a release, and a click are mouse and pointer events with the type `mouse`, a drag that the page does not cancel scrolls the page as a finger does, and a key types into the field that has the focus. The page gets no touch events and no pinch. The soft keyboard shows while a field of the page has the focus, and its text goes into the field. The inspector of `-devtools` is the Web Inspector of Safari on the Mac, on iOS 16.4 and later. A bundled app needs `ztk bundle --allow webview`. |
        | Windows | WebView2 (Edge), opened at run time | Yes, on Windows 10 1903 and later with the WebView2 Runtime. The page draws into the widget, as on Linux. |
        | Android | `android.webkit.WebView`, in a window over the Tk surface | Yes, in an app of `ztk bundle --allow webview`. The page is in a window of its own at the place of the widget, cut to the part that the parents of the widget show, so it gets the touches, the gestures, and the soft keyboard of Android. A touch in the page gives it the keys, and a touch outside it or the focus of a widget of Tk gives them back. `ztk::snapshot` of the widget has no page. The bridge script runs first in a page of `-html`. In a page of `-url` it runs at the start and at the end of the load, so the scripts of the page can run before it. `engine` gives `android-webview`. |
        | Web | an `<iframe>` over the canvas | Yes, with the grant `allow: ["webview"]` of `mount` in `web/ztk.js`. A page of `-html` is a sandboxed `srcdoc` with an opaque origin, and the bridge, `eval`, `call`, and `emit` work in it. A page of `-url` gets no bridge script, so `eval` and `call` wait until their time ends. The iframe is above the canvas, so it is cut to the part that the parents of the widget show, and it hides when the widget is not viewable. `-navigate` sees no request, `-devtools` has no effect (the inspector of the browser shows the iframe), `title` and `<<WebviewTitle>>` of a page of `-url` do not come, and a web view in a toplevel other than `.` draws under that toplevel. `engine` gives `iframe`. |
        | Headless | a placeholder box with the URL | `load`, `html`, `url`, `bind`, and `on` work. `eval` and `call` give `ZTK WEBVIEW NOENGINE`. |
        | Chromium | CEF, the package `chromium` of `ztk get`, with `-engine chromium` and the grant `chromium` | Linux with glibc: yes, offscreen with no display and no GPU, as for WebKitGTK. The sandbox of Chromium is off, because a download into the cache cannot have the `chrome-sandbox` of root. The pages run in the renderer processes of Chromium. `-devtools` has no effect yet, and a page of `-html` is a data URL with a `<base>` element for the base URL. macOS: yes, offscreen as on Linux, with the run loop of macOS. The subprocesses of Chromium are the `ztk` program, as on Linux, with no helper app. Windows: planned ([ztk#1871](https://github.com/beetlebugorg/ztk/issues/1871)). There the widget uses the web view of the system. `engine` gives `chromium VERSION`. |
    }
    returns {The path name of the widget.}
    example {
        ztk::webview .w -width 320 -height 200 -html {
            <button onclick="ztk.call('add', 2, 3).then(r => ztk.emit('sum', r))">Add</button>
        }
        .w bind add {apply {{a b} {expr {$a + $b}}}}
        .w on sum {apply {{n} {puts "sum: $n"}}}
        pack .w -fill both -expand 1
        .w url
    } about:blank -note {The headless backend shows a placeholder, so the page does not run here.}
    example {winfo class [ztk::webview .cls]} Webview
    error {ztk::webview .x -engine foo} {ztk::webview: bad engine "foo": must be system, chromium, or webkit} {ZTK WEBVIEW ENGINE}
    error {ztk::webview .y -foo 1} {unknown option "-foo"} {TK LOOKUP OPTION -foo}
    error {ztk::webview} {wrong # args: should be "ztk::webview pathName ?-option value ...?"} {TCL WRONGARGS}
    event <<WebviewLoaded>> {A page finished its load. `%d` is the URL.}
    event <<WebviewTitle>> {The title of the page changed. `%d` is the title.}
    event <<WebviewRequest>> {A request of the page ended, after `traffic on` with Chromium. `%d` is a dict of the request: see `traffic`.}
    event <<WebviewDownload>> {A download started, went on, or ended, with `-downloads` and Chromium. `%d` is a dict: `id`, `url`, `file`, `state` (`progress`, `complete`, `canceled`, or `interrupted`), `received` and `total` in bytes, and `percent`.}
    event <<WebviewCodecs>> {A page asked for a media type of H.264, H.265, or AAC that the engine does not play, such as `video/mp4; codecs="avc1.42E01E"`: with `canPlayType`, `MediaSource.isTypeSupported`, or a `<video>` or `<audio>` source. `%d` is the type. It comes once for each type and page. The package `chromium-codecs` plays these types. `bind .w <<WebviewCodecs>> {ztk::webview::offerCodecs %W %d}` offers its download: it asks once for each run of the app, downloads the package with [`ztk::get`](commands/get/), and says that the next start of the app uses it.}
    event <<WebviewNavigate>> {The main frame moved to a new URL, after `-navigate` allowed it. `%d` is the URL.}
    option -background {
        value COLOR
        type color
        default {from the theme}
        dbname background
        dbclass Background
        summary {The color of the box before the first frame of the page, and of the placeholder.}
        description {
            The color of the box before the first frame of the page, and of the placeholder. The short form is `-bg`.
        }
        example {
            ztk::webview .bg -background #ffeeaa
            .bg cget -background
        } {#ffeeaa}
        error {ztk::webview .bg2 -background nocolor} {unknown color name "nocolor"} {TK LOOKUP COLOR nocolor}
    }
    option -borderwidth {
        value DISTANCE
        type {screen distance}
        default 0
        dbname borderWidth
        dbclass BorderWidth
        summary {The width of the border around the page.}
        description {
            The width of the border. The short form is `-bd`.
        }
        example {
            ztk::webview .bw -borderwidth 2
            .bw cget -borderwidth
        } 2
        error {ztk::webview .bw2 -borderwidth x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ztk::webview .bw2 -borderwidth x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -cursor {
        value CURSOR
        type cursor
        default {}
        dbname cursor
        dbclass Cursor
        summary {The cursor over the widget.}
        description {
            The name of the cursor that shows while the pointer is over the widget. An empty value uses the cursor of the parent.
        }
        example {
            ztk::webview .cu -cursor hand2
            .cu cget -cursor
        } hand2
        noerrors {An option with a value that is not a cursor name is stored as given, as for each other widget of ztk.}
    }
    option -devtools {
        value BOOLEAN
        type boolean
        default 0
        dbname devtools
        dbclass Devtools
        summary {Turns on the inspector of the engine, where the engine has one.}
        description {
            1 turns on the inspector of the engine, where the engine has one.
        }
        example {
            ztk::webview .dt -devtools 1
            .dt cget -devtools
        } 1
        error {ztk::webview .dt2 -devtools maybe} {expected boolean value but got "maybe"} {TCL VALUE NUMBER}
    }
    option -downloads {
        value FOLDER
        type string
        default {}
        dbname downloads
        dbclass Downloads
        summary {The folder of the downloads of the page, with Chromium.}
        description {
            The absolute path of the folder where a download of the page goes, with the Chromium engine. The file gets the name that the server suggests, in that folder. `<<WebviewDownload>>` gives the progress. An empty value, the default, stops each download. Other engines do not use it.
        }
        example {
            ztk::webview .dl -downloads /tmp
            .dl cget -downloads
        } /tmp
        noerrors {The widget stores each string.}
    }
    option -engine {
        value ENGINE
        type string
        default system
        dbname engine
        dbclass Engine
        values {system chromium webkit}
        choice system {The web view of the system.}
        choice chromium {The Chromium engine, the package of `ztk get chromium`, with the grant `chromium` of the embedder (`ztk --allow chromium`).}
        choice webkit {WebKit: the web view of the system on Linux, macOS, and iOS. On the other platforms the widget uses the web view of the system, and `PATHNAME engine -reason` gives the reason.}
        summary {The engine that shows the page.}
        description {
            Read at the create of the widget. When Chromium cannot run, or WebKit is not the web view of the system, the widget uses the web view of the system, and `PATHNAME engine -reason` gives the reason.
        }
        example {
            ztk::webview .en -engine chromium
            .en cget -engine
        } chromium
        error {ztk::webview .en2 -engine foo} {ztk::webview: bad engine "foo": must be system, chromium, or webkit} {ZTK WEBVIEW ENGINE}
    }
    option -height {
        value HEIGHT
        type {screen distance}
        default 300
        dbname height
        dbclass Height
        summary {The requested height of the widget.}
        description {
            The requested height of the widget.
        }
        example {
            ztk::webview .ht -height 120
            .ht cget -height
        } 120
        error {ztk::webview .ht2 -height x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ztk::webview .ht2 -height x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    option -html {
        value TEXT
        type string
        default {}
        dbname html
        dbclass Html
        summary {The text of a page to show in place of `-url`.}
        description {
            The text of a page to show in place of `-url`. Its base URL is `about:blank`.
        }
        example {
            ztk::webview .ml -html {<p>Hi</p>}
            .ml cget -html
        } {<p>Hi</p>}
        noerrors {Each string is a valid page.}
    }
    option -navigate {
        value COMMAND
        type {command prefix}
        default {}
        dbname navigate
        dbclass Command
        summary {A command that runs before each navigation of the main frame.}
        description {
            Runs before each navigation of the main frame, with the URL appended. A false result blocks the navigation. An error blocks it and goes to `bgerror`. An empty value allows each navigation. In Zig, Go, and Rust the callback gets the URL and cannot block it.
        }
        example {
            ztk::webview .nv -navigate {string match https://*}
            .nv cget -navigate
        } {string match https://*}
        noerrors {The widget stores each string and runs it at the navigation.}
    }
    option -request {
        value COMMAND
        type {command prefix}
        default {}
        dbname request
        dbclass Command
        summary {A command that answers each request of the page, with Chromium.}
        description {
            Runs before each request of the page with the Chromium engine, with a dict appended: `id`, `method`, `url`, and `type` (as in `traffic`). The request waits for the result, a dict with these keys, each one optional:

            - `block`: a true value stops the request.
            - `url`: the request goes to this URL.
            - `headers`: a dict of headers that the request gets.
            - `status`, `mime`, `body`: the response comes from Tcl, with the HTTP status (200 by default), the MIME type, and the body as UTF-8 text, and the request goes to no server.

            An empty result lets the request go on. An error, or a bad dict, lets the request go on as it is and goes to `bgerror`. An empty value turns it off. Other engines do not run it. In Zig, Go, and Rust the callback gets the dict and cannot answer.
        }
        example {
            ztk::webview .rq -request answer
            .rq cget -request
        } answer
        noerrors {The widget stores each string and runs it at each request.}
    }
    option -relief {
        value RELIEF
        type relief
        default flat
        dbname relief
        dbclass Relief
        summary {The relief of the border.}
        description {
            The relief of the border, as for other widgets.
        }
        example {
            ztk::webview .rl -relief sunken
            .rl cget -relief
        } sunken
        error {ztk::webview .rl2 -relief x} {bad relief "x": must be flat, groove, raised, ridge, solid, or sunken} {TCL LOOKUP INDEX relief x}
    }
    option -takefocus {
        value BOOLEAN
        type string
        default 1
        dbname takeFocus
        dbclass TakeFocus
        summary {Whether the Tab key moves the focus to the widget.}
        description {
            As for other widgets. The default is 1.
        }
        example {
            ztk::webview .tf
            .tf cget -takefocus
        } 1
        noerrors {The option stores each value as given, as in Tk.}
    }
    option -url {
        value URL
        type string
        default {}
        dbname url
        dbclass Url
        summary {The page to load.}
        description {
            The page to load when the widget maps for the first time, and at each later change.
        }
        example {
            ztk::webview .ul -url about:blank
            .ul cget -url
        } about:blank
        noerrors {Each string is a valid URL for the widget. The engine reports a load that fails.}
    }
    option -width {
        value WIDTH
        type {screen distance}
        default 400
        dbname width
        dbclass Width
        summary {The requested width of the widget.}
        description {
            The requested width of the widget.
        }
        example {
            ztk::webview .wd -width 200
            .wd cget -width
        } 200
        error {ztk::webview .wd2 -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ztk::webview .wd2 -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
    subcommand load {
        synopsis {PATHNAME load URL}
        summary {Loads a page.}
        description {
            Loads the page at URL.
        }
        returns {An empty string.}
        see {{ztk::webview html}}
        example {
            ztk::webview .ld
            .ld load http://example.com/
            .ld url
        } http://example.com/
        error {ztk::webview .ld2; .ld2 load} {wrong # args: should be ".ld2 load url"} {TCL WRONGARGS}
    }
    subcommand html {
        synopsis {PATHNAME html TEXT ?BASEURL?}
        summary {Shows the text as a page.}
        description {
            Shows TEXT as a page. Relative links of the page resolve against BASEURL. The default of BASEURL is `about:blank`.
        }
        returns {An empty string.}
        see {{ztk::webview load}}
        example {
            ztk::webview .hm
            .hm html <p>hi</p> http://example.com/
            .hm url
        } http://example.com/
        error {ztk::webview .hm2; .hm2 html} {wrong # args: should be ".hm2 html text ?baseurl?"} {TCL WRONGARGS}
    }
    subcommand eval {
        synopsis {PATHNAME eval ?-command CMD? ?-errorcommand CMD? ?-timeout MS? SCRIPT}
        summary {Runs JavaScript in the page and gives its completion value.}
        description {
            Runs the JavaScript text in the page and gives its completion value. A value that is a Promise is awaited. With `-command`, `eval` returns at once, and CMD runs later with the value appended.

            `-errorcommand CMD` runs with the message of the JavaScript error appended. With no `-errorcommand`, the error goes to `bgerror`. `-timeout MS` is the longest wait of a call with no `-command`. The default is 10000.
        }
        returns {The value of the script, or an empty string with `-command`.}
        see {{ztk::webview call}}
        example {
            ztk::webview .ev
            list [catch {.ev eval {1 + 1}} msg] $msg
        } {1 {ztk::webview: the placeholder runs no JavaScript}} -note {In a page with an engine, `.ev eval {1 + 1}` gives 2.}
        error {ztk::webview .ev2; .ev2 eval {1 + 1}} {ztk::webview: the placeholder runs no JavaScript} {ZTK WEBVIEW NOENGINE}
        option -command {
            type {script}
            summary {Returns at once and runs CMD later with the value appended.}
        }
        option -errorcommand {
            type {script}
            summary {Runs CMD with the message of the JavaScript error appended.}
        }
        option -timeout {
            type {integer}
            summary {Sets the longest wait in milliseconds of a call with no `-command`.}
        }
    }
    subcommand call {
        synopsis {PATHNAME call ?-json? ?-command CMD? ?-errorcommand CMD? ?-timeout MS? FUNCTION ?ARG ...?}
        summary {Calls a function of the page and gives its result.}
        description {
            Calls a function of the page, such as `app.update`, with the arguments, and gives its result as `eval` does. FUNCTION is a path of names from the global object, and `call` uses no `eval` of JavaScript.

            With `-json`, each ARG is JSON text, in place of a string. `-command`, `-errorcommand`, and `-timeout` work as for `eval`.
        }
        returns {The result of the function, or an empty string with `-command`.}
        see {{ztk::webview eval}}
        example {
            ztk::webview .cl
            list [catch {.cl call app.update 1} msg] $msg
        } {1 {ztk::webview: the placeholder runs no JavaScript}} -note {In a page with an engine, `.cl call app.update 1` gives the result of `app.update(1)`.}
        error {ztk::webview .cl2; .cl2 call app.update} {ztk::webview: the placeholder runs no JavaScript} {ZTK WEBVIEW NOENGINE}
        option -json {
            type {flag}
            summary {Takes each ARG as JSON text.}
        }
        option -command {
            type {script}
            summary {Returns at once and runs CMD later with the result appended.}
        }
        option -errorcommand {
            type {script}
            summary {Runs CMD with the message of an error appended.}
        }
        option -timeout {
            type {integer}
            summary {Sets the longest wait in milliseconds.}
        }
    }
    subcommand emit {
        synopsis {PATHNAME emit ?-json? EVENT ?DATA?}
        summary {Sends an event to the page.}
        description {
            Calls each listener of the page that `ztk.on(EVENT, fn)` added, with DATA. With `-json`, DATA is JSON text, in place of a string.
        }
        returns {An empty string.}
        see {{ztk::webview on}}
        example {
            ztk::webview .em
            .em emit tick 5
        } {}
        error {ztk::webview .em2; .em2 emit -json tick {x y}} {ztk::webview: bad JSON text "x y"} {ZTK WEBVIEW JSON}
        option -json {
            type {flag}
            summary {Takes DATA as JSON text.}
        }
    }
    subcommand bind {
        synopsis {PATHNAME bind ?-json? NAME ?CMD?}
        summary {Sets the command that a call of the page runs.}
        description {
            Sets the command that `ztk.call(NAME, ...)` of the page runs. The arguments of the call are appended to CMD. An empty CMD removes the name. With no CMD, gives the command of NAME. With `-json`, the result of CMD is JSON text, in place of a string.
        }
        returns {The command of NAME with no CMD, else an empty string.}
        see {{ztk::webview on}}
        example {
            ztk::webview .bd
            .bd bind add {expr}
            .bd bind add
        } expr
        error {ztk::webview .bd2; .bd2 bind} {wrong # args: should be ".bd2 bind ?-json? name ?cmd?"} {TCL WRONGARGS}
        option -json {
            type {flag}
            summary {Makes the result of CMD JSON text.}
        }
    }
    subcommand on {
        synopsis {PATHNAME on EVENT ?CMD?}
        summary {Sets the command that an event of the page runs.}
        description {
            Sets the command that `ztk.emit(EVENT, data)` of the page runs, with the data appended. An empty CMD removes it. With no CMD, gives the command of EVENT.
        }
        returns {The command of EVENT with no CMD, else an empty string.}
        see {{ztk::webview bind}}
        example {
            ztk::webview .on
            .on on sum {puts}
            .on on sum
        } puts
        error {ztk::webview .on2; .on2 on} {wrong # args: should be ".on2 on event ?cmd?"} {TCL WRONGARGS}
    }
    subcommand back {
        synopsis {PATHNAME back}
        summary {Moves back in the history.}
        description {
            Moves back one page in the history of the widget.
        }
        returns {An empty string.}
        see {{ztk::webview forward}}
        example {
            ztk::webview .bk
            .bk back
        } {}
        error {ztk::webview .bk2; .bk2 back now} {wrong # args: should be ".bk2 back"} {TCL WRONGARGS}
    }
    subcommand forward {
        synopsis {PATHNAME forward}
        summary {Moves forward in the history.}
        description {
            Moves forward one page in the history of the widget.
        }
        returns {An empty string.}
        see {{ztk::webview back}}
        example {
            ztk::webview .fw
            .fw forward
        } {}
        error {ztk::webview .fw2; .fw2 forward now} {wrong # args: should be ".fw2 forward"} {TCL WRONGARGS}
    }
    subcommand reload {
        synopsis {PATHNAME reload}
        summary {Loads the page again.}
        description {
            Loads the current page again.
        }
        returns {An empty string.}
        see {{ztk::webview stop}}
        example {
            ztk::webview .rd
            .rd reload
        } {}
        error {ztk::webview .rd2; .rd2 reload now} {wrong # args: should be ".rd2 reload"} {TCL WRONGARGS}
    }
    subcommand stop {
        synopsis {PATHNAME stop}
        summary {Stops the load of the page.}
        description {
            Stops the load that runs now.
        }
        returns {An empty string.}
        see {{ztk::webview reload}}
        example {
            ztk::webview .sp
            .sp stop
        } {}
        error {ztk::webview .sp2; .sp2 stop now} {wrong # args: should be ".sp2 stop"} {TCL WRONGARGS}
    }
    subcommand url {
        synopsis {PATHNAME url}
        summary {Gives the URL of the page.}
        description {
            Gives the URL of the page.
        }
        returns {The URL.}
        see {{ztk::webview title}}
        example {
            ztk::webview .ur -url about:blank
            .ur url
        } about:blank
        error {ztk::webview .ur2; .ur2 url now} {wrong # args: should be ".ur2 url"} {TCL WRONGARGS}
    }
    subcommand title {
        synopsis {PATHNAME title}
        summary {Gives the title of the page.}
        description {
            Gives the title of the page. A new title also sends `<<WebviewTitle>>`.
        }
        returns {The title, or an empty string.}
        see {{ztk::webview url}}
        example {
            ztk::webview .ti
            .ti title
        } {}
        error {ztk::webview .ti2; .ti2 title now} {wrong # args: should be ".ti2 title"} {TCL WRONGARGS}
    }
    subcommand engine {
        synopsis {PATHNAME engine}
        synopsis {PATHNAME engine -reason}
        summary {Gives the name and the version of the web view.}
        description {
            Gives the name and the version of the web view, such as `webkitgtk 2.54.1`, `wkwebview 22625.1.29.11.27`, or `webview2 158.0.4370.61`, or `none` for the placeholder.

            `engine -reason` gives the reason why Chromium does not run after `-engine chromium`, such as ``the Chromium engine is not installed: run `ztk get chromium` ``, or an empty string.
        }
        returns {The name and the version of the engine, or the reason.}
        see {{ztk::webview cget}}
        example {
            ztk::webview .eg
            .eg engine
        } none
        error {ztk::webview .eg2; .eg2 engine now} {wrong # args: should be ".eg2 engine ?-reason?"} {TCL WRONGARGS}
    }
    subcommand cookies {
        synopsis {PATHNAME cookies get ?URL?}
        synopsis {PATHNAME cookies set NAME VALUE ?-option value ...?}
        synopsis {PATHNAME cookies delete NAME ?-option value ...?}
        summary {Reads, sets, and deletes the cookies of the web view.}
        description {
            `cookies get` gives a list of the cookies, each a dict with the keys of the DevTools Protocol, such as `name`, `value`, `domain`, `path`, `expires`, `secure`, and `httpOnly`. With URL it gives only the cookies that a request to URL sends.

            `cookies set` sets the cookie NAME to VALUE. Its options are `-url`, `-domain`, `-path`, `-secure`, `-httponly`, and `-expires`, the time of the end in seconds since 1970; a cookie with no `-expires` ends with the session. `-url` or `-domain` names the site of the cookie.

            `cookies delete` deletes the cookies NAME of `-url`, or of `-domain` and `-path`.

            Only the Chromium engine (`-engine chromium`) has the cookies: it uses the domain Network of the DevTools Protocol. Other engines give an error with the code `ZTK WEBVIEW UNSUPPORTED`.
        }
        returns {The list of the cookies, or an empty string.}
        see {{ztk::webview devtools}}
        example {
            ztk::webview .ck
            catch {.ck cookies get}
        } 1
        error {ztk::webview .ck2; .ck2 cookies get} {ztk::webview: the engine none has no DevTools Protocol} {ZTK WEBVIEW UNSUPPORTED}
        error {ztk::webview .ck3; .ck3 cookies set a b -nope 1} {bad option "-nope": must be -domain, -expires, -httponly, -path, -secure, or -url} {TCL LOOKUP INDEX option -nope}
    }
    subcommand devtools {
        synopsis {PATHNAME devtools call ?-command CMD? ?-errorcommand CMD? ?-timeout MS? METHOD ?PARAMS?}
        synopsis {PATHNAME devtools on EVENT ?SCRIPT?}
        summary {Calls a method of the Chrome DevTools Protocol, or runs a script at its events.}
        description {
            `devtools call` sends METHOD of the Chrome DevTools Protocol, such as `Runtime.evaluate` or `Page.captureScreenshot`, with PARAMS, a JSON object (`{}` by default). It waits for the result and gives it as a Tcl value: a JSON object becomes a dict, and an array a list. With `-command`, the call does not wait: CMD runs later with the result appended, and `-errorcommand` with the message of an error. `-timeout` gives the longest wait in milliseconds, 10000 by default.

            `devtools on` runs SCRIPT with the parameters of each event EVENT, such as `Network.responseReceived`, appended as a dict. A domain sends its events after its method `enable`, such as `Network.enable`. An empty SCRIPT removes it, and with no SCRIPT `devtools on` gives the script.

            Only the Chromium engine (`-engine chromium`) has the DevTools Protocol. Other engines give an error with the code `ZTK WEBVIEW UNSUPPORTED`. An error of the method has the code `ZTK WEBVIEW DEVTOOLS`.
        }
        returns {The result of the method as a Tcl value, an empty string, or the script of the event.}
        see {{ztk::webview eval} {ztk::webview traffic}}
        example {
            ztk::webview .dt
            .dt devtools on Network.requestWillBeSent
        } {}
        error {ztk::webview .dt2; .dt2 devtools call Runtime.enable} {ztk::webview: the engine none has no DevTools Protocol} {ZTK WEBVIEW UNSUPPORTED}
        error {ztk::webview .dt3; .dt3 devtools call Runtime.evaluate {[1}} {ztk::webview: bad JSON text "[1"} {ZTK WEBVIEW JSON}
        option -command {
            type {script}
            summary {Returns at once and runs CMD later with the result appended.}
        }
        option -errorcommand {
            type {script}
            summary {Runs CMD with the message of an error appended.}
        }
        option -timeout {
            type {integer}
            summary {Sets the longest wait in milliseconds, 10000 by default.}
        }
    }
    subcommand traffic {
        synopsis {PATHNAME traffic}
        synopsis {PATHNAME traffic BOOLEAN}
        summary {Turns on or off the events of the requests of the page.}
        description {
            With a true value, each request of the page sends `<<WebviewRequest>>` when it ends, and `%d` is a dict with these keys:

            - `id`: the id of the request in the engine.
            - `method`: the HTTP method, such as `GET`.
            - `url`: the URL.
            - `type`: the kind of resource: `mainframe`, `subframe`, `stylesheet`, `script`, `image`, `font`, `xhr`, `media`, `favicon`, or another name.
            - `status`: the HTTP status, or 0 when the request got no response.
            - `mime`: the MIME type of the response.
            - `bytes`: the bytes of the body that the page got.
            - `start`, `response`, `end`: the times of the start, of the response, and of the end, in milliseconds after `traffic on`.
            - `error`: an empty string, `canceled`, or `net error N` with the error number N of Chromium.

            With no value, `traffic` gives 1 or 0. Only the Chromium engine (`-engine chromium`) has the events of the requests. Other engines give an error with the code `ZTK WEBVIEW UNSUPPORTED`.
        }
        returns {An empty string, or 1 or 0 with no value.}
        see {{ztk::webview engine}}
        example {
            ztk::webview .tr
            .tr traffic
        } 0
        error {ztk::webview .tr2; .tr2 traffic on} {ztk::webview: the engine none has no traffic} {ZTK WEBVIEW UNSUPPORTED}
    }
    subcommand cget {
        synopsis {PATHNAME cget OPTION}
        summary {Gives the value of an option of the widget.}
        description {
            Gives the value of OPTION, with its full name. A short form such as `-bg` works.
        }
        returns {The value of the option.}
        see {{ztk::webview configure}}
        example {
            ztk::webview .cg -width 200
            .cg cget -width
        } 200
        error {ztk::webview .cg2; .cg2 cget -nope} {unknown option "-nope"} {TK LOOKUP OPTION -nope}
    }
    subcommand configure {
        synopsis {PATHNAME configure}
        synopsis {PATHNAME configure OPTION}
        synopsis {PATHNAME configure OPTION VALUE ?OPTION VALUE ...?}
        summary {Gives or sets the options of the widget.}
        description {
            With no argument, gives a list with an entry for each option. With one OPTION, gives its entry. With pairs of options and values, sets each option in order and gives an empty string. A change of `-url` or `-html` loads the new page.
        }
        returns {An entry, a list of entries, or an empty string.}
        see {{ztk::webview cget}}
        example {
            ztk::webview .cf
            .cf configure -width
        } {-width width Width 400 400}
        error {ztk::webview .cf2; .cf2 configure -width x} {bad screen distance "x"} {TK VALUE PIXELS} -tcl 8.6
        error {ztk::webview .cf2; .cf2 configure -width x} {expected screen distance but got "x"} {TK VALUE PIXELS} -tcl 9.1
    }
}
