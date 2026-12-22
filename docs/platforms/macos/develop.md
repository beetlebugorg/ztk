# Develop on macOS

This page is the loop of a developer on a Mac: run a script, find a bug, test the window, and make an app for other people. Each step uses the `ztk` program of [Install](install.md).

## Run a script

```sh
ztk app.tcl
```

The program runs until the last window closes or the script calls `exit`. After you change the script, close the window and run the command again.

| Output | Where it goes |
|---|---|
| `puts` | The terminal. |
| An error in a binding or a `-command` | The terminal. The window stays open. |
| An error in the main script | The terminal. The program ends with the status 1. |

The words after the script name go to `$argv`. The flags before it change the program:

| Option | Description |
|---|---|
| `--dark` | Uses the dark scheme. With no flag, the window follows the appearance of macOS. |
| `--allow a,b` | Turns on more capabilities of the script, such as `exec` or `socket`. The file commands, the file channels, and the clock are on with no flag. |
| `--root DIR` | Keeps the file commands in one folder. |
| `--tcl 8.6` | Runs the script as Tcl and Tk 8.6. The default is 9.1. |

[The ztk program](../../cli.md) has each flag, and [Quick start](../../quickstart.md) has a first script with a style sheet.

## Find a bug

`ztk::debug` tells you why a widget looks or acts as it does. It gives the source of each option, the geometry chain of a size, and what ran for a click.

```tcl
ztk::debug sources on
ttk::button .ok -text Save
pack .ok
.ok configure -state disabled
puts [ztk::debug why .ok -state]
```

The output names the line that set the option. [Debugging](../../debugging.md) has each tool, and `ztk --mcp app.tcl` gives them to an agent.

## See the window with no screen

`--headless` draws the window with the CPU renderer and opens no window. With `--screenshot`, it writes the last frame to a PNG file:

```sh
ztk --headless --scale 2 --exit-after-frames 2 --screenshot app.png app.tcl
```

A headless picture has the look of ztk on Linux, or the look of macOS with `--look macos`. The headless program has no Core Text, so it draws with the fonts of ztk. Use it for tests and for a check of the layout.

## Test the window

A test drives the window with `ztk::inject` and reads it with `ztk::tree`. It runs with `--headless`, so the same test runs on a Mac, in CI on Linux, and on Windows.

```sh
ztk --headless test.tcl
```

[For agents](../../agents.md#a-check-script) has a test that clicks a button and checks the count.

## Make an app

`ztk bundle` writes a Mac app, a folder `Name.app`, from the main script and its files:

```sh
ztk bundle -o Notes.app --icon notes.png --id org.example.notes \
    --version 1.2 notes.tcl lib/ images/
open Notes.app
```

<!-- figure: macos-bundle | The app Notes.app in a Finder window, with its icon | The app of `ztk bundle` in Finder. -->

The app folder has these parts:

| Part | What it is |
|---|---|
| `Contents/MacOS/Notes` | A copy of the `ztk` program. |
| `Contents/Resources/app` | The scripts and the files, each at its path relative to the main script. This folder is the root of the file commands. |
| `Contents/Resources/AppIcon.icns` | The icon set, made from the PNG. |
| `Contents/Resources/ztk.conf` | The name of the main script and the capabilities. |
| `Contents/Info.plist` | The name, the identifier, and the version. |

The words of the command line of the app go to `$argv`, so a flag cannot add a capability. The options of `ztk bundle` for a Mac app:

| Option | Description |
|---|---|
| `-o Name.app` | The app to write. The name of the app comes from it. |
| `--name NAME` | Another name for the app. |
| `--id ID` | The bundle identifier. The default is `org.ztk.` and the name. |
| `--version V` | The version. The default is 1.0. |
| `--icon FILE` | The icon: a square 8-bit RGBA PNG, 1,024 pixels or less, or an SVG. An SVG file (the subset of `image create photo -format svg`) is drawn at each size, so each size is sharp. |
| `--allow CAPS` | The capabilities of the app. The default is `file,channels,clock`. |
| `--url-scheme NAME` | A URL scheme of the app. A link of it opens the app with `<<OpenURL>>` ([Open a link or a file](../phones.md#open-a-link-or-a-file-in-the-app)). |
| `--file-type EXT` | A file extension of the app. Finder opens such a file with the app, with `<<OpenFile>>`. |
| `--menu-bar-only` | No Dock icon and no menu bar, for an app that lives in a menu bar icon ([macOS features](features.md#an-icon-in-the-menu-bar)). |
| `--target T` | `aarch64-macos` or `x86_64-macos`, for an app of the other kind of Mac. |
| `--no-sign` | Leaves the app unsigned. |
| `--mac-identity ID` | Signs the app with this identity for another Mac, below. |
| `--notarize PROFILE` | Notarizes the signed app and staples the ticket, below. |
| `--sign-dry-run` | Prints the commands of the signature and of the notarization, and runs none. |

`ZTK_HEADLESS=1` runs the app with no window, for a test of the app itself:

```sh
ZTK_HEADLESS=1 Notes.app/Contents/MacOS/Notes
```

A Linux or a Windows computer can also make a Mac app. Give `--target aarch64-macos`, and the Mac program of that target with `--runner` or in `lib/ztk/runtime/aarch64-macos/` next to `ztk`. An app from Windows needs `chmod +x Name.app/Contents/MacOS/Name` on the Mac.

## Sign and notarize the app

`ztk bundle` gives the app an ad hoc signature, so it runs on the Mac that made it. Another Mac opens only an app with a Developer ID signature and a notarization from Apple. Both steps need an Apple Developer account.

### Open an app with an ad hoc signature

A browser marks a file that it downloads, and Gatekeeper then refuses an app with an ad hoc signature: the Finder says that it cannot check the app. A user who trusts the app opens it in one of two ways:

- Open the app one time, then click **Open Anyway** in **System Settings > Privacy & Security**, and confirm.
- Remove the mark in a terminal, then open the app:

  ```sh
  xattr -d com.apple.quarantine Notes.app
  ```

A copy by `cp`, `scp`, or a USB disk has no mark, so it opens with no step.

### Sign with a Developer ID

Give the identity of your certificate, as `security find-identity -v -p codesigning` names it, and the keychain profile of `notarytool`:

```sh
xcrun notarytool store-credentials notary     # one time: saves the profile
ztk bundle -o Notes.app --mac-identity "Developer ID Application: Your Name (TEAMID)" \
    --notarize notary notes.tcl lib/
```

`ztk bundle` then runs these commands, and stops at the first that fails:

```sh
codesign --force --options runtime --timestamp --entitlements Notes.app.entitlements \
    --sign 'Developer ID Application: Your Name (TEAMID)' Notes.app
ditto -c -k --keepParent Notes.app Notes.zip
xcrun notarytool submit Notes.zip --keychain-profile notary --wait
xcrun stapler staple Notes.app
```

- `--options runtime` turns on the hardened runtime, which the notarization needs.
- The entitlements file has `com.apple.security.cs.allow-jit`, because the Tcl interpreter of ztk has a JIT compiler.
- Without `--notarize`, only `codesign` runs.
- `ZTK_MAC_SIGN_IDENTITY` gives the identity when there is no `--mac-identity`.

`--sign-dry-run` prints the commands and runs none, on any computer, so a CI job checks them with no certificate. The certificate and the password of `notarytool` stay in the keychain of the Mac that signs, and never in the project. Check the result with `spctl -a -vv Notes.app`: it says `accepted` and `source=Notarized Developer ID`.

Give the app to other people as the stapled `Notes.app` in a zip or a disk image. They drag it to the Applications folder.

The next page, [Widgets](widgets.md), shows how the widgets look and act on macOS.
