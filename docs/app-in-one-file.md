# An app in one file

You have a script that works, and somebody else wants to run it. `ztk bundle` makes one program file of the script and of `ztk` itself, so that person installs nothing.

## Make the file

`ztk bundle` with an output name that has no `.app` writes one program file: a copy of the `ztk` program with the app in it.

```sh
ztk bundle -o notes notes.tcl lib/ images/
ztk bundle -o notes.exe --target x86_64-windows --runner ztk.exe notes.tcl
```

The first file is the main script. Each file keeps its path relative to the main script, so a script that finds a file next to it in the source folder finds it in the app too. The top folder of the app is the deepest folder that has the main script and each other file and folder. For example, `ztk bundle -o demo examples/demo.tcl examples/demo.css` gives `//zipfs:/app/demo.tcl` and `//zipfs:/app/demo.css`, and `ztk bundle -o notes app/notes.tcl lib/` gives `//zipfs:/app/app/notes.tcl` and `//zipfs:/app/lib/`. `ztk::style load` reads style sheets from the folder of the main script in the app too. `--allow` sets the capabilities of the app, and the default is `file,channels`. The program reads no flag: each word of its command line goes to `$argv`. `ZTK_HEADLESS=1` in the environment runs the app with the headless backend and the CPU renderer, as `--headless` does for `ztk`. The app also reads `ZTK_NO_ANIMATION`, `ZTK_RENDERER`, and `ZTK_FRAME_STATS`. [The ztk program](cli.md#ztk-bundle) lists them.

A program file for Windows (`--target x86_64-windows`, or this computer on Windows) gets the resources of a Windows app: the icon of `--icon` (an `.ico`, a `.png` of 256 pixels or less, or an `.svg`, drawn at 16 to 256 pixels), a manifest with per-monitor DPI and version 6 of the common controls, and the version information of `--name` and `--version`, which Explorer shows in the properties of the file. It uses the GUI subsystem, so it opens no console window. Started from a terminal, it writes `puts` and its errors to that terminal. `--console` gives a program with a console window of its own.

`--sign-cert FILE` with `--sign-key FILE` gives a Windows program an Authenticode signature, from any host and with no `signtool`. The certificate file is PEM, with the certificate of the signer first and then the rest of its chain. The key file is PEM with no password, with a P-256, P-384, or RSA key. The signature has no timestamp, so Windows accepts it only while the certificate is valid.

```sh
ztk bundle -o notes.exe --target x86_64-windows --sign-cert signer.pem --sign-key signer-key.pem notes.tcl
```

On Linux, `--desktop` also writes a desktop entry and an icon next to the program file: `ztk bundle -o notes --desktop --name "My Notes" --icon notes.png notes.tcl` gives `notes`, `notes.desktop`, and `notes.png` (256 pixels or less, or 256 pixels from an SVG). The entry has `Exec=notes`, so put the program in a folder of `PATH` such as `~/.local/bin`, the entry in `~/.local/share/applications`, and the icon in `~/.local/share/icons/hicolor/256x256/apps`. A bundled program gives its file name as the app id of its Wayland window, so the desktop finds the entry and its icon. A renamed program needs an entry of the new name.

`wm iconphoto` sets the icon of the window on Linux. On X11 the photos go in the property `_NET_WM_ICON`. On Wayland they go to the compositor with the protocol `xdg-toplevel-icon-v1`, and a compositor without the protocol shows the icon of the desktop entry.

With `--target` and an output name that ends in `.app`, the target is `aarch64-macos` or `x86_64-macos`, and `ztk bundle` writes a macOS app folder (see [Develop on macOS](platforms/macos/develop.md#make-an-app)).

The default target is the computer that runs `ztk bundle`, with the `ztk` program itself as the copy. For another target, give the `ztk` program of that target with `--runner`, or put it in `lib/ztk/runtime/TARGET/` next to the folder of `ztk`. `zig build runtimes` builds the program of each target into `zig-out/lib/ztk/runtime/`, so `zig-out/bin/ztk bundle --target T` finds it. Each one has the full GUI backend of its platform: Wayland, X11, the direct backend, and Vulkan on Linux (a static program), AppKit and Metal on macOS, and Win32 and Direct3D 12 on Windows. `-Druntime-targets=x86_64-linux,aarch64-macos` builds a part of them. The targets are `x86_64-linux`, `aarch64-linux`, `x86_64-macos`, `aarch64-macos`, and `x86_64-windows`. A macOS file gets an ad hoc signature. The form of the file is the form of `ztcl build` of ztcl.

## The runtimes

The runtime of a target is the `ztk` program of that target, the one that `ztk bundle --target`, `ztk --ios`, and `ztk --android` put in an app. `ztk runtime install TARGET` downloads it from the release of the same version of ztk, checks its signature and its SHA-256, and keeps it in the cache of the user. `ztk bundle` asks before it downloads a missing runtime, and downloads with no question in CI with `--yes` or `ZTK_RUNTIME_DOWNLOAD=1`. [Runtimes](runtimes.md) has the commands, the cache, the checks, and the build from source.

## A smaller app

`ztk bundle --strip` writes one program file with a ztk program that has only the parts the scripts use. It is the strip mode of `ztcl build` ([Strip a program](https://github.com/beetlebugorg/ztcl/blob/main/docs/strip.md)) with the widget classes of ztk as features too: `text`, `terminal`, `canvas`, `treeview`, and `notebook`. The build scans the scripts, maps each command and `package require` to a feature, and runs `zig build runtimes -Ddrop=...` in the source folder of ztk, into a cache folder.

```sh
ztk bundle --strip --trust-scan -o notes notes.tcl lib/
```

- The source folder is `--src DIR`, or the folder of `ZTK_SRC`, or the folder two levels above the `ztk` program. Zig is `ZIG` or `zig` on the `PATH`.
- A Tk program calls each widget through its path, such as `$w configure`, so the scan finds computed command names in most programs. By default each such site keeps every widget class and command group. `--trust-scan` keeps a class only when a literal word of the scripts names it, such as `canvas` or `ttk::treeview`.
- `--keep LIST`, `--drop-module LIST`, `--check`, `--test FILE`, and `--profile` work as in `ztcl build`. The manifest is `ztk-strip.txt` in the current folder.
- A call of a widget class that the build left out gives the error `command "canvas" is not in this build`, with the flag that keeps it.
- The strip mode writes one program file: an output name with no `.app`.

With 1.0.0-beta.28 on x86-64 Linux, the counter example (`examples/counter.tcl`) is a file of 30,617,185 bytes with the full program. With `--strip --trust-scan` it is 27,238,547 bytes, and it has no `text`, `canvas`, `treeview`, or `notebook`. The build of that smaller program took 7 minutes on a computer with four cores.
