# Security

ztk is experimental, and this version is a beta. Do not use it to run scripts from a source that you do not trust. To report a vulnerability, see [Report a vulnerability](#report-a-vulnerability).

In short:

- A script in the `ztk` program has the files of the user, the file channels, and the clock by default, as a script of `wish` has them. It has no socket, no process, and no environment.
- The `ztk` program sets no compute limit and no memory limit.
- An app in WebAssembly from an https URL runs in a sandbox with no capability, its own clipboard, and a memory limit of 1 GiB.
- A program that embeds the ztk library gives a script only the capabilities that the program turns on.
- ztk runs on the ztcl interpreter. The [security model of ztcl](https://beetlebug.org/ztcl/security/) applies to each script.

## The trust boundary

The program that runs ztk is the embedder, and it is trusted: the `ztk` program, a bundled app, a Zig program with the ztk library, or a web page. These are trusted as much as the user:

- A Tcl script that you give to the `ztk` program.
- A `.wasm` file that you give to the `ztk` program as a file. It gets the same capabilities as a script.
- A bundled app.

An app from an https URL is not trusted. It runs in the sandbox of [Apps from a URL](#apps-from-a-url).

## The `ztk` program

The `ztk` program turns on three capabilities of ztcl with no flag. `src/main.zig` sets them, and the docs build checks that the "On" rows of this table agree with it.

| Capability | What it adds | Default in `ztk` |
|---|---|---|
| `file` | `file`, `glob`, `cd`, `pwd`, the file dialogs, and the paths of `ztk::recent` and `ztk::taskbar`. | On |
| `channels` | `open`, `source`, `read`, `gets`, `puts` to a channel, and the other channel commands. `image create photo -file` reads its file through `open`. | On |
| `clock` | `clock`, `time`, and `timerate`. | On |
| `hotkey` | `ztk::hotkey`: global shortcuts of the desktop. This grant is of ztk, and ztcl has no such capability. | Off |
| `webview` | `ztk::webview`: a page of the web view of the system, which reaches the network and the files of its origin. This grant is of ztk. | Off |
| The other capabilities of ztcl | `socket`, `exec`, `env`, `thread`, `event`, `package`, and the others of the [table of ztcl](https://beetlebug.org/ztcl/security/#capabilities). | Off |

`--allow a,b` turns on more capabilities, with the names of the `ztcl` runner, `hotkey`, and `webview`. As in ztcl, `exec` includes `env`: a program of `exec` reads the environment anyway, so `--allow exec` also gives the array `env`, and `exec` and `auto_execok` search the `PATH` of the process. These commands work with no capability:

- `after`, `update`, and the event loop of the window.
- `interp create`. At its first call, the ztk library turns on the capability `interp` of ztcl. A child interpreter never has more capabilities than its parent, so a child gets no host access from it.
- `package require` of the modules built into ztcl.
- `clipboard` and `selection`.

### Asking at the first use

In a window run of `ztk script.tcl` or `ztk run`, the first use of a command of a capability that is off opens a dialog of ztk: "Allow once", "Always allow", and "Don't allow". Allow turns on the capability for the run and runs the command, so the script gets no error. "Always allow" also writes a line to `~/.ztcl_allow`, the store of `ztcl run`: for the real path and the text of the script, or for the folder and the code of the project. The next run of the same script starts with the capability. "Don't allow", Escape, Return on "Don't allow", and the close button give the error `invalid command name`, and the dialog does not come again for that capability in the run.

The dialog asks only for a command of the table of `errreport.ofCommand` (`src/errreport.zig`). It does not come with `--headless`, in a bundled app, for a child interpreter, or while another of its dialogs is open. A connection that the network policy refuses opens the same dialog with the host and the port, and "Allow once" and "Don't allow" (below).

A script cannot answer the dialog. Its widgets are sealed (`src/capask.zig`): their paths are not commands, `winfo children`, `focus`, `destroy`, `bind`, and `event generate` do not reach them, and they run no binding of the script. A click or a key of `ztk::inject` or `event generate` that the grab sends to the dialog is dropped. Only the input of the window system answers it.

### Files and `--root`

With no `--root`, the file commands use the real paths of the host, with symlinks followed. A script reads and writes each file that the user can read and write.

`--root DIR` keeps the file commands and the file channels in DIR, which a script sees as `/`. `..` and symlinks cannot leave DIR. `ztk::taskbar add` needs a real path of the host, so it gives an error with `--root`.

`ztk::style load` reads style sheets from the folder of the script, also with `--root`. It reads only files below that folder, with each symlink resolved.

### The network

With `--allow socket`, a script reaches only this computer by default: `socket` connects only to a loopback address. This is the network policy `loopback` of ztcl. `--net POLICY` sets another policy:

| Policy | What `socket` reaches |
|---|---|
| `loopback` | This computer only. It is the default. |
| `allow=LIST` | The hosts, address ranges, and ports of the list, with commas between them, such as `allow=example.com:443,10.0.0.0/8,[::1]:8080`. A port range is `PORT-PORT`. |
| `any` | Each host. |

In a window run, a connection of the main interpreter that the policy refuses asks the user first: "Allow once" adds a rule for that host and port to the policy until the run ends, and the connection opens. "Don't allow" gives the error, and the dialog does not come again for that host and port in the run. The dialog has no "Always allow": a project keeps a policy in its key `net`. A child interpreter and `--headless` get the error.

A project file can ask for a policy with the key `net`, such as `net allow=api.example.com:443`. `ztk run` applies a policy other than `loopback` only with the consent of the user. On a terminal, it asks the question, and an answer other than `y` stops the run. With no terminal, the user gives the same policy with `--net`, and with no `--net` the run stops with status 2 and names the flag. `--net` with another policy than the key is an error.

A bundled app has the policy `loopback`.

### Limits

The `ztk` program has no `--compute` flag and no `--mem` flag, so a script has no compute limit and no memory limit. `ztk::limit -compute UNITS -memory BYTES script` runs one script with lower limits, for example a script of a user in a child interpreter. See [`ztk::limit`](docs/commands/limit.md).

The JIT of ztcl is on. A macOS app of `ztk bundle` has the entitlement `com.apple.security.cs.allow-jit` for it.

### Bundled apps

`ztk bundle --allow CAPS` sets the capabilities of the app. The default is `file,channels,clock`. A bundled app reads no flag of the command line, so a user cannot add a capability at the start. An app in one program file also reads its own files from its zip mount (`embedded`).

## Apps from a URL

`ztk https://HOST/app.wasm` downloads a WebAssembly module and runs it as an app. `src/wasmapp.zig` sets these rules:

- The URL on the command line must start with `https://`. The file has at most 64 MB and must start with the magic number of WebAssembly. A Tcl script from a URL does not run.
- The interpreter has no capability of ztcl. `--allow` and `--root` with a URL are an error.
- Before the module starts, the sandbox removes each command that reaches outside the window of the app: `send`, `interp`, `package`, `source`, `open`, `file`, `exec`, `socket`, `load`, the file dialogs, `ztk::hotkey`, `ztk::tray`, `ztk::recent`, `ztk::taskbar`, `ztk::dnd`, `ztk::toast`, `ztk::terminal`, `ztk::webview`, `ztk::inject`, `ztk::snapshot`, `ztk::debug`, the commands of `ztk::mac` and `ztk::win`, and each `ztcl::` command except `ztcl::wasm`.
- The app has its own clipboard. It does not read and does not write the clipboard of the system.
- The memory limit is 1 GiB for the interpreter and the module.

The sandbox does not limit these things:

- What the app draws in its own windows. An app can show a window that looks like the window of another program. Read the address before you type a password into it.
- CPU time. The app has no compute limit, so a module can keep the processor busy. Close the window of an app that does not answer.

The module runs in the WebAssembly engine of ztcl. On x86-64 Linux and macOS, the engine compiles the module to machine code, so the engine and its JIT are part of the attack surface. [Rust, Go, or JavaScript](docs/other-languages/README.md#run-an-app-from-a-url) has the steps to run an app.

## The ztk library

The ztk library turns on no capability of ztcl, except `interp` at the first call of `interp`. It reaches the host only through its backend. A program that embeds it decides each capability and each limit. See [Embed in Zig](docs/embedding.md).

In the browser, the page is the embedder. A script there has no file, network, or process access.

The [playground](https://beetlebug.org/ztk/play/index.html) shows a script from a `#code=` link in its editor and waits for the reader to press Run. The script has no saved files, and the page sets a compute limit and a memory limit. The test options of its address act only on a loopback host.

## The desktop

A script in the `ztk` program reaches parts of the desktop through the backend of each system:

| Part | What a script can do | Notes |
|---|---|---|
| The clipboard | Read and write the text of the clipboard of the system with `clipboard`. | Windows, macOS, and Wayland. On X11, the clipboard is local to the app. In the browser, the `clipboard` command is local to the app. The Copy, Cut, and Paste of the browser (its keys and its menu) move text between the widget with the focus and the clipboard of the system, as the user asks for each one. |
| Drag and drop | Get the paths of the files and the text that the user drops on a window of `ztk::dnd`. Start a drag out of a window. | [`ztk::dnd`](docs/commands/dnd.md) |
| File dialogs | Show the dialog of the system and get the path that the user picks. | They need `file`. On Linux they go through the `FileChooser` portal when the session bus has one. |
| Global shortcuts | Get a key of the desktop with `ztk::hotkey`. | Only with `--allow hotkey`. |
| Web pages | Show a page of the web view of the system with `ztk::webview`, and call the commands of `bind` from its JavaScript. | Only with `--allow webview`. [`ztk::webview`](docs/reference/ztk-webview.tcl) |
| The tray, the taskbar, recent documents, and notifications | `ztk::tray`, `ztk::taskbar`, `ztk::recent`, and `ztk::toast`. | [The ztk:: commands](docs/commands/README.md) |

## Tools that drive the UI

These tools act on the widgets of the app with no person at the keyboard:

- `ztk::inject` sends pointer, wheel, key, and text events to the widgets of the app.
- `ztk::debug` gives the state of each widget, the trace of each event, and images of the window.
- `ztk --mcp app.tcl` runs the app on the headless backend and serves the MCP tools of `ztk::debug` on stdin and stdout. The tool `tcl_eval` runs each script that the client sends, with the capabilities of the program. Treat the MCP client as trusted.

Each script has `ztk::inject` and `ztk::debug`. They act only on the windows of the app. An app from a URL has neither of them. See [MCP tools](docs/debug/mcp.md).

## Tests of the security model

These tests prove the rules of this page. `zig build test` runs the unit tests, and the scripts of `tests/` run on the `ztk` program.

| Rule | Test |
|---|---|
| A grant of ztk is off until `--allow` turns it on, and the error names the grant | `webview: no grant is an error with a code` (`src/tests/webview.zig`); `missing names the capability of a command and of HOME` (`src/errreport.zig`) |
| The Chromium engine needs its own grant | `webview: -engine chromium needs its own grant, and a bad engine is an error (ztk#1871)` (`src/tests/webview.zig`) |
| The dialog of the first use runs the command after Allow, gives the error after "Don't allow" and does not ask again, and asks no question for a child interpreter | `capask: Allow once runs the command, and a second use asks no more`, `capask: Don't allow gives the error, and the dialog does not come again`, and `capask: a child interpreter gets the error and no dialog` (`src/tests/capask.zig`) |
| A script reaches no widget of the dialog, and its clicks and keys do not answer it | `capask: a script reaches no widget of the dialog and its events are dropped` (`src/tests/capask.zig`) |
| A refused connection asks; "Allow once" adds one rule and keeps the loopback, and "Don't allow" asks no more for that host and port | `capask: a refused connection asks; Allow once adds a rule, and Don't allow asks no more` (`src/tests/capask.zig`) |
| "Always allow" writes one line for the script, and no other script reads it | `capask: Always allow writes one line, and the next run reads it` (`src/tests/capask.zig`) |
| A file dialog needs `file` | `filedialog: the errors of the options and of the capability` (`src/tests/filedialog.zig`) |
| A file that the system opens in the app, out of the root folder, is copied into the root | `inject: a file out of the root folder is copied to /ztk-opened (#904)` (`src/tests/inject.zig`) |
| A network policy other than `loopback` needs the consent of the user | `runproject: the network policy needs consent unless it is loopback` (`src/runproject.zig`) |
| An app from a URL runs with no capability and without the commands of the host | `wasm app: a module of a URL runs with no capability and without the host commands` (`src/tests/wasmapp.zig`) |
| A test file of `ztk test` has no capability of the host | `ztk test: the file has no capability of the host` (`src/testproject.zig`) |
| The saves of a game stay in memory with no folder and no capability, and in the root folder with one | `game: with no folder of the app and no capability file, the saves stay in memory` and `game: with the capability file and a root folder, the saves go to the root` (`src/game/game_tests.zig`) |
| No sound plays with no `audio` capability | `splash: the jingle is silent with no audio capability` (`src/tests/splash.zig`) |
| The APIs of one platform give an error on another | `mobile: ztk::ios is absent from a backend with no native views` (`src/tests/mobile.zig`); `tray: a direct command of Windows gives ZTK WIN UNAVAILABLE on another backend` (`src/tests/tray.zig`) |
| The capabilities of a bundle become the permissions of its Android manifest, and no more | `the capabilities give the permissions of the Android manifest` (`src/bundle.zig`) |
| A bad file of the user cannot crash the program | `png: decode refuses bad input` (`src/tests/scene.zig`); `a GIF wider than 32,768 pixels is refused` (`src/base/gif.zig`); `peres: a file that is not a program is refused` (`src/tests/peres.zig`) |
| An isolated thread runs in the sandbox of the system | `tests/isolation.sh`: a thread of `-isolation process` on the `ztk` program, with a dynamic and a static build |

The rules of the interpreter, such as the capabilities, the root folder, the network policy, and the limits, have the tests of ztcl: [the security page of ztcl](https://beetlebug.org/ztcl/security/) lists them, and the [Tcl compatibility of ztcl](https://beetlebug.org/ztcl/compatibility/) gives the results of `safe.test` and `interp.test`.

## Report a vulnerability

Send a private report through the GitHub **Security** tab of [beetlebugorg/ztk](https://github.com/beetlebugorg/ztk/security/advisories/new). Do not file a public issue.

You can also write to [opensource@beetlebug.org](mailto:opensource@beetlebug.org). Put "security" in the subject.

Include these items:

- The smallest script or module that shows the problem.
- The output of `ztk --version`, and the system and the backend.
- The command line: the flags, the capabilities, and the root folder.
- What happened, and what you expected.

A problem in the interpreter goes to [ztcl](https://github.com/beetlebugorg/ztcl/security/advisories/new). Report it to ztk when you are not sure.

The docs site publishes this file, `SECURITY.md` of the repository, as its [Security](https://beetlebug.org/ztk/security/) page.
