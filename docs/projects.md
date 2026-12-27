# Run a project

A project is a folder with a project file, `ztcl.project`, that names its first script, its files, and its capabilities. `ztk run` starts the project of the current folder:

```sh
cd examples/usecases/csv-window
ztk run sample/bank.csv
```

The project file is the one of ztcl. [Projects](https://beetlebug.org/ztcl/projects/) in the docs of ztcl has each key. An app has the kind `app`:

```tcl
format   1
kind     app
name     csv-window
version  0.1.0
tcl      9.1
main     csv-window.tcl
files    {csvlib.tcl}
data     {sample}
allow    {file channels clock}
```

## How ztk run works

- ztk reads `ztcl.project` and runs no script for it. A key that ztcl does not know, or a key given two times, is an error with its line.
- The files of `main`, `files`, and `data` go into a payload, the same one as `ztk bundle` makes. The program sees them at `//zipfs:/app/`, read-only, so `[file dirname [info script]]` and `source` find the files of the project. A file that the project file does not list is not there.
- The key `extensions` names folders of commands in Rust or Go (ztcl#2379). A `Cargo.toml` or a `go.mod` with no key is no extension. The build runs code of the project (a `build.rs`, a `go:generate`) before the app has a capability, so `ztk run` and `ztk test` build the extensions only with the flag `--build-extensions`, and stop with a message without it. They compile each one to WebAssembly with cargo or go, put the modules into the payload with a first script, `ext/load.tcl`, and run that script before `main` or before each test file. A module whose sources did not change comes from `build/ext/cache`. `ztk bundle` puts them in the program file, or in `ext.zip` of a macOS or iOS app folder, which the app mounts read only, so the modules load with no capability `file`. An APK has them in `assets/ext.zip`, mounted the same way. A web bundle has no extensions yet. With the capability `file`, a module gets the current folder of the program as its WASI folder `/`, so the file functions of Rust and Go work with relative paths. The example [`examples/polyglot`](https://github.com/beetlebugorg/ztk/tree/main/examples/polyglot) has one extension in each language.
- The app has the capabilities of `allow`, and no other: also not the defaults of ztk. `ztk run` asks for them before the run. `ztk run --allow` gives the answer in advance, as `ztcl run --allow` does, for a run with no terminal or window; a capability of `--allow` that is not in `allow` does not go to the app.
- The key `allow` also names the grants of ztk: `webview`, `chromium` (which gives `webview` too), and `hotkey`. They get the same question, and the answer "always" holds for them until the code changes. With no window, the question is on the terminal; with no terminal, `--allow webview,chromium` gives them.
- The flags of ztk come after `run`, such as `--headless`, `--dark`, or `--root DIR`. The first word that is not a flag of ztk starts the words of the script: `ztk run --root . -demo` gives `-demo` to the script.
- On macOS, `ztk run --ios [ARG ...]`, or `ztk --ios run [ARG ...]`, runs the project as an app in the iOS Simulator, as `ztk --ios main.tcl` runs a script. The app has `main`, `files`, `data`, the key `allow`, and the keys of `targets` for iOS, as with `ztk bundle --target aarch64-ios-simulator`. `--allow` adds to the key `allow`, and the words after the flags go to the script.
- A bundled app reads no `ztcl.project`, and gives each word of its command line to its script: `MyApp.app/Contents/MacOS/myapp run test` runs the main script of the app with the words `run test`.

## Bundle a project

`ztk bundle` with no script reads the `ztcl.project` of the current folder:

```sh
cd examples/usecases/csv-window
ztk bundle
```

With no `-o`, the key `name` gives the output, as the project writes it: `csv-window.app` on macOS, and the program `csv-window` on Linux and Windows. With `--target`, the target picks the form: `csv-window.app` for macOS, `csv-window-ios.app` for an iOS device, `csv-window-ios-simulator.app` for the iOS Simulator, and `csv-window.apk` for Android. Each target has its own folder, so a Mac app and a Simulator app of one project can stay side by side. `-o` gives another path. A bundle into an app that exists replaces that app.

The bundle gets `main`, the paths of `files` and `data`, and the keys `name`, `id`, `version`, `tcl`, `icon`, and `allow`. A flag such as `--allow` or `--name` replaces its key. With an empty `allow`, the app has no capability.

The key `exec_env` lists the variables of the environment that a program of `exec` gets, for example `exec_env {PATH HOME LANG=C}`. A word `NAME=VALUE` sets the variable. It gets no other variable. Without the key it gets each one. `ztk run` follows the key too. On Android a program of `exec` gets no variable at all, and a card of `--target pi-zero2` refuses the key.

### Document types

An app that opens and saves its own files declares each type of file in the key `documents` of a target, as a list of dicts (ztk#2346):

```tcl
targets {
    ios {
        documents {
            {name Drawing ext vsvg mime application/x-vector-drawing role editor}
            {name SVG ext svg uti public.svg-image role viewer}
        }
    }
}
```

| Key | Value |
|---|---|
| `name` | The name of the type in the dialogs and the menus. The default is the first extension. |
| `ext` | One or more extensions, with no dot. |
| `mime` | The MIME type. The default is the known type of the first extension, or `application/x-EXT`. |
| `uti` | The Uniform Type Identifier of macOS and iOS. The default is `ID.EXT`, from the key `id` and the first extension. |
| `icon` | A PNG for the files of the type. |
| `role` | `editor`: the app opens and saves the files. `viewer` (the default): it opens them. `none`: it only exports them. |

The bundle writes the form of each platform:

- macOS and iOS: `CFBundleDocumentTypes` with the role and the rank of each type. A type of the app, with no `uti` or a `uti` below `id`, goes in `UTExportedTypeDeclarations`, with the rank `Owner`. A type of another app goes in `UTImportedTypeDeclarations`. A type of the system, such as `public.svg-image`, needs no declaration.
- Android: an intent filter of `VIEW` with the MIME type of each type, and `EDIT` too for an editor. A type with the role `none` gets no filter.
- Linux, with `--desktop`: `MimeType` and `%F` in `NAME.desktop`, and `NAME-mime.xml` with a glob for each extension of a type of the app. `xdg-mime install NAME-mime.xml` adds the types to the system.

`--file-type EXT` adds a type with the role `viewer`. The pinned release of ztcl reads `documents` in the targets `ios` and `android`; a key `documents` at the top of the project, for every target, needs the next release of ztcl.

## Test a project

`ztk test` runs the test files of the project of the current folder with Tk, on the headless backend. It runs the files of its words, or else each file `*.test` in the folder of the key `tests`:

```tcl
# tests/twice.test
source [file join [file dirname [info script]] .. lib x.tcl]
test twice-1 {} -body { twice 2 } -result 4
test entry-1 {} -body {
    entry .e
    .e insert 0 hello
    .e get
} -result hello
```

```
$ ztk test
tests/twice.test:	Total	2	Passed	2	Skipped	0	Failed	0
```

- Each file runs in a new interpreter and a new app. The files of `main`, `files`, `data`, and `tests` are at `//zipfs:/app/`, as with `ztk run`.
- The file has the capability `embedded` only, as in `ztcl test`: no file of the host, no channel, no process, no socket, and no clock.
- A file can get more capabilities from the key `allow` of the project, when you give them with `--allow`. `ztk test --allow audio` gives `audio` to each file. A line `#: allow audio` at the top of a file, before its first command, says that the file needs it: with no `--allow audio`, the file is an error and does not run, so the files of a project do not give themselves a capability. A capability that the key `allow` does not have is an error:

  ```tcl
  # tests/sound.test
  #: allow audio
  test sound-1 {} -body { llength [info commands ztcl::audio] } -result 1
  ```
- The commands of tcltest are there: `test`, with its short form and the options `-constraints`, `-setup`, `-body`, `-cleanup`, `-result`, `-returnCodes`, `-match`, `-output`, and `-errorOutput`, and `testConstraint`, `customMatch`, and `cleanupTests`. It is the tcltest of `ztcl test`, a part of the package of Tcl.
- A failed test prints the report of tcltest. An error of a file counts as a failure of the file. `exit` in a file is an error.
- The status is 0 when each test passes, and 1 otherwise, so a CI job can run `ztk test`.

A script that ztk runs also has the package: `package require tcltest` gives the same commands.

## The examples

Each example of `examples/usecases/` is a project:

| Folder | Command |
|---|---|
| `csv-window` | `ztk run sample/bank.csv` |
| `log-dashboard` | `ztk run --root . app.log` |
| `plugin-host` | `ztk run --root .` |

`--root .` keeps the file commands in the folder. The plugin host needs it: a plugin runs in a child process, and a plugin with `file` reads only the root folder.
