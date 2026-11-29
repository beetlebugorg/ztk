# Develop on macOS

This page is the loop of a developer on a Mac: run a script, find a bug, test the window, and make an app for other people. Each step uses the `ztk` program of [Install](install.md).

## Run a script

```sh
ztk app.tcl
```

The script opens its windows, and the program runs until the last window closes or the script calls `exit`. `puts` and the errors of the script go to the terminal. An error in a binding or a `-command` script prints its message there, and the window stays open. An error in the main script ends the program with the status 1.

After you change the script, close the window and run the command again. [Quick start](../../quickstart.md) has a first script with a style sheet.

The words after the script name go to `$argv`. The flags before it change the program:

| Flag | What it does |
|---|---|
| `--dark` | Uses the dark scheme. With no flag, the window follows the appearance of macOS. |
| `--allow a,b` | Turns on more capabilities of the script, such as `exec` or `socket`. The file commands, the file channels, and the clock are on with no flag. |
| `--root DIR` | Keeps the file commands in one folder. |
| `--tcl 8.6` | Runs the script as Tcl and Tk 8.6. The default is 9.1. |

[The ztk program](../../cli.md) has each flag.

## Find a bug

`ztk::debug` tells you why a widget looks or acts as it does: the source of each option, the geometry chain of its size, and what ran for a click.

```tcl
ztk::debug sources on
ttk::button .ok -text Save
pack .ok
.ok configure -state disabled
puts [ztk::debug why .ok -state]
```

The output names the line that set the option. [Debugging](../../debugging.md) has each tool. `ztk --mcp app.tcl` gives the same tools to an agent.

## See the window with no screen

`--headless` draws the window with the CPU renderer and opens no window. With `--screenshot`, it writes the last frame to a PNG file:

```sh
ztk --headless --scale 2 --exit-after-frames 2 --screenshot app.png app.tcl
```

A headless picture has the look of ztk on Linux. The headless program has no AppKit theme and no Core Text. Use it for tests and for a check of the layout.

## Test the window

A test script drives the window with `ztk::inject` and reads it with `ztk::tree`. This test clicks a button and checks the count:

```tcl
set n 0
ttk::button .go -text Count -command {incr ::n}
pack .go -padx 20 -pady 20
update
lassign [lsearch -inline -index 0 [ztk::tree .] .go] path class x y w h
ztk::inject . motion [expr {$x + $w / 2}] [expr {$y + $h / 2}]
ztk::inject . press 1 [expr {$x + $w / 2}] [expr {$y + $h / 2}]
ztk::inject . release 1 [expr {$x + $w / 2}] [expr {$y + $h / 2}]
update
puts [expr {$n == 1 ? "pass" : "fail"}]
exit
```

`ztk --headless test.tcl` prints `pass`. The test runs the same on a Mac, on Linux in CI, and on Windows. [For agents](../../agents.md) has more about `ztk::tree` and `ztk::inject`.

## Make an app

`ztk bundle` writes a Mac app, a folder `Name.app`, from the main script and its files:

```sh
ztk bundle -o Notes.app --icon notes.png --id org.example.notes \
    --version 1.2 notes.tcl lib/ images/
open Notes.app
```

The app has a copy of the `ztk` program, the scripts and the files in `Contents/Resources/app`, an icon set made from the PNG, and an `Info.plist`. Each file keeps its path relative to the main script. The app runs its main script with the folder `app` as the root of the file commands. The words of the command line of the app go to `$argv`, so a flag cannot add a capability.

| Option | What it does |
|---|---|
| `-o Name.app` | The app to write. The name of the app comes from it. |
| `--name NAME` | Another name for the app. |
| `--id ID` | The bundle identifier. The default is `org.ztk.` and the name. |
| `--version V` | The version. The default is 1.0. |
| `--icon FILE.png` | The icon: a square 8-bit RGBA PNG, 1,024 pixels or less. |
| `--allow CAPS` | The capabilities of the app. The default is `file,channels,clock`. |
| `--menu-bar-only` | No Dock icon and no menu bar, for an app that lives in a menu bar icon ([macOS features](features.md#an-icon-in-the-menu-bar)). |
| `--target T` | `aarch64-macos` or `x86_64-macos`, for an app of the other kind of Mac. |
| `--no-sign` | Leaves the app unsigned. |

`ZTK_HEADLESS=1` runs the app with no window, for a test of the app itself:

```sh
ZTK_HEADLESS=1 Notes.app/Contents/MacOS/Notes
```

A Linux or a Windows computer can also make a Mac app. Give `--target aarch64-macos` and the Mac program of that target in `lib/ztk/runtime/aarch64-macos/` next to `ztk`, or with `--runner`. Windows has no mode bits for files, so run `chmod +x Name.app/Contents/MacOS/Name` on the Mac.

## Sign and notarize the app

`ztk bundle` gives the app an ad hoc signature, so it runs on the Mac that made it. A Mac of another person opens only an app with a Developer ID signature and a notarization from Apple. Each step needs an Apple Developer account.

1. Sign the app with your Developer ID and the hardened runtime. Give the entitlement `com.apple.security.cs.allow-jit` in a plist, because the Tcl interpreter of ztk has a JIT compiler:

   ```sh
   codesign --force --options runtime --timestamp \
     --entitlements jit.plist \
     --sign "Developer ID Application: Your Name (TEAMID)" Notes.app
   ```

2. Send a zip of the app to Apple, wait for the answer, and staple the ticket to the app:

   ```sh
   ditto -c -k --keepParent Notes.app Notes.zip
   xcrun notarytool submit Notes.zip --keychain-profile notary --wait
   xcrun stapler staple Notes.app
   ```

   `xcrun notarytool store-credentials notary` saves the profile one time.

The file `jit.plist` has one key:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.cs.allow-jit</key><true/>
</dict></plist>
```

Give the app to other people as the stapled `Notes.app` in a zip or a disk image. They drag it to the Applications folder.

The next page, [Widgets](widgets.md), shows how the widgets look and act on macOS.
