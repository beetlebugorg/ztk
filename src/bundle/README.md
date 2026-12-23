# src/bundle: turn a script into an app

This folder makes apps from Tcl scripts. `ztk bundle` writes a program for Linux or Windows, an app for macOS, iOS, or Android, a web page, or an SD card for a Raspberry Pi. An app has a copy of a ready ztk program (a runtime) with the scripts added, so no compiler runs for a normal bundle.

The folder also has the commands around that job: `ztk runtime` and `ztk get` download signed parts of a release, `ztk sdk` installs the libraries for C, Go, and Rust, `ztk image` writes a disk image to an SD card, and `ztk --android` and `ztk --ios` run a script on a device or a simulator.

The command itself is still one folder up, in `src/bundle.zig`, with `appbin.zig`, `machosign.zig`, `peres.zig`, and `pesign.zig`. Start there.

## How it works

Follow this command on a Mac or a Linux computer:

```sh
ztk bundle -o hello.exe --target x86_64-windows main.tcl
```

1. `src/main.zig` gives the words after `bundle` to `run` in `src/bundle.zig`. `run` reads the flags, or the file `ztcl.project` when there is no script. It then picks the form of the output from `--target` and the end of the output name.
2. `singleFiles` asks `runtimePath` for the ztk program of Windows. The order is: `--runner`, then `../lib/ztk/runtime/TARGET/` next to the running program, then the running program itself when the target is the host, then the cache of the user. With the consent of the user it downloads the runtime (`runtimes.zig`), and the runtime installs only when its signature and its hash are correct.
3. `windowsProgram` adds the icon, the manifest, and the version as resources (`peres.zig`).
4. `appbin.buildFor` packs the scripts in a zip with a manifest of the capabilities, and puts the zip in the slot of the program.
5. `pesign.sign` signs the result when `--sign-cert` is there.

When the person starts `hello.exe`, `appbin.own` in `main.zig` finds the zip in the program. `appbin.mount` mounts it at `//zipfs:/app`, and ztk runs the main script. The words of the command line go to the script, so a flag cannot add a capability.

The other forms start in the same `run`: `androidApp` for an `.apk`, `iosApp` and `iosIpa` for iOS, `webZip` for `--target web`, and `piCard` for `--target pi-zero2`. A macOS `.app` is the last part of `run`. It keeps the scripts as files and its settings in `ztk.conf`, which `start` in `src/bundle.zig` reads.

## Where to look

| To change | Open |
|---|---|
| A flag of `ztk bundle`, or its help text | `run` and `usage` in `src/bundle.zig` |
| The Android manifest and the files of the APK | `apk.zig`, with `axml.zig` (binary XML), `arsc.zig` (resources), and `zipw.zig` (the zip) |
| The signature of an APK | `apksign.zig` |
| The Java classes in an APK | `dexztk.zig` lists them, and `dex.zig` encodes them |
| The `Info.plist` of an iOS app | `iosplist.zig` |
| The icon of an app | `apkicon.zig`, `iosicon.zig`, `icns` in `src/bundle.zig`, or `src/peres.zig` |
| URL schemes and file types that an app opens | `opentypes.zig` |
| The launch page of a web app | `launch.html` and `webzip.zig` |
| The warnings about a script on the web | `rules` in `webcheck.zig` |
| The commands that a web app has for its files | `webapp.zig` |
| The list of targets with a runtime | `target_list` in `runtimes.zig` |
| `ztk runtime`, `ztk get`, `ztk sdk`, `ztk image` | `runtimecmd.zig`, `getcmd.zig`, `sdkcmd.zig`, `imagecmd.zig` |
| The card of the Raspberry Pi | `piimage.zig` and `pifirmware.zig` |

## What to watch out for

- **The order of the steps for Windows is fixed.** The resources go in first, then the scripts, then the signature. `peres.zig` gives an error for a program that has data after its last section, and the signature must cover the scripts.
- **A rule of the web check is in two places.** Each rule of `webcheck.zig` is also a row of `docs/web-port.md`, and a unit test fails when they differ.
- **`runtime-key.txt` is the public key of the releases.** Each download is checked with it. A different key makes the program reject the runtimes of the project.
- **A download needs consent.** It comes from a question on the terminal, from `--yes`, or from `ZTK_RUNTIME_DOWNLOAD=1`. Keep new code on the path of `runtimes.obtain`.
- **The firmware of the Raspberry Pi is closed.** `pifirmware.zig` downloads it for each user. It never goes in git or in a release.
- **The writers work on any host.** The Android, Windows, and ad hoc macOS signatures need no tool of the platform. The icon of an iOS app and a Developer ID signature do need the tools of Apple.

## How to test it

The unit tests are at the end of each file. The tests of the Windows parts are `src/tests/peres.zig` and `src/tests/pesign.zig`. The filter is a part of the name of a test:

```sh
zig build test -Dtest-filter=bundle
zig build test -Dtest-filter=webcheck
```

These scripts run the real command after `zig build`:

| Script | What it checks |
|---|---|
| `tests/bundle-headless.sh` | One program file that runs with no display. |
| `tests/bundle-ios-plist.sh` | The `Info.plist` of iOS, with no Mac. |
| `tests/bundle-backends.sh` | Each target that `zig build runtimes` built. |
| `tests/web-check.sh`, `tests/web-zip.sh`, `tests/web-serve.sh` | The web form. |
| `tests/pi-card.sh` | The SD card image, with no board. |
| `tests/runtime-download.sh`, `tests/get-download.sh` | The downloads, from a server on this computer. |
| `tests/android-app.sh`, `tests/ios-sim.sh` | An app on an emulator or in the Simulator. |

## Read more

- [Run and bundle](https://beetlebug.org/ztk/cli/): each flag.
- [Runtimes](https://beetlebug.org/ztk/runtimes/) and [Run a project](https://beetlebug.org/ztk/projects/).
- [Put an app on the web](https://beetlebug.org/ztk/web-port/).
- [Android](../../docs/dev/android.md) and [iOS](../../docs/dev/ios.md): the state of each backend.
- [The release process](../../docs/dev/release.md): who signs the runtimes.
