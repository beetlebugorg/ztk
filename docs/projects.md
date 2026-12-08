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
- The app has the capabilities of `allow`, and no other: also not the defaults of ztk. `ztk run` asks for them before the run. `ztk run --allow` gives the answer in advance, as `ztcl run --allow` does, for a run with no terminal or window; a capability of `--allow` that is not in `allow` does not go to the app.
- The flags of ztk come after `run`, such as `--headless`, `--dark`, or `--root DIR`. The first word that is not a flag of ztk starts the words of the script: `ztk run --root . -demo` gives `-demo` to the script.

## Bundle a project

`ztk bundle` with no script reads the `ztcl.project` of the current folder:

```sh
cd examples/usecases/csv-window
ztk bundle
```

With no `-o`, the key `name` gives the output: `Csv-window.app` on macOS, and the program `csv-window` on Linux and Windows. With `--target`, the target picks the form: an `.app` for macOS and iOS, and an `.apk` for Android. `-o` gives another path.

The bundle gets `main`, the paths of `files` and `data`, and the keys `name`, `id`, `version`, `tcl`, `icon`, and `allow`. A flag such as `--allow` or `--name` replaces its key. With an empty `allow`, the app has no capability.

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
