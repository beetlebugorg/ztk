# The ztk program

This page has each form of the command line of `ztk`: the flags of a run, `ztk bundle`, `ztk runtime`, `ztk get`, and `ztk sdk`. It comes from the help texts of the program (`ztk --help`, `ztk bundle --help`, `ztk runtime --help`, `ztk get --help`, and `ztk sdk --help`), through `tools/cli-doc.sh`.

`ztk script.tcl` runs a Tk script in a window. The flags of the interpreter, such as `--allow`, `--root`, and `--tcl`, are those of ztcl: see [the ztcl program](https://beetlebug.org/ztcl/cli/).

## A run and its flags

```text
usage: ztk [flags] script.tcl [arguments]
       ztk [flags]                                         on a terminal: an empty window and the shell of ztcl, with Tk
       ztk [flags] < commands                              with no terminal: the commands come on stdin, as in wish
       ztk [flags] app.wasm                                a WebAssembly app with the interface tk
       ztk [flags] https://HOST/app.wasm                   the same from a URL, in a sandbox with no capability
       ztk bundle -o Name.app [options] main.tcl [files]   (ztk bundle for its options)
       ztk runtime list|install|update|remove|prune|path   the runtimes of ztk bundle (ztk runtime --help)
       ztk get NAME[@VERSION]|list|update|remove|path      the packages of ztk, such as chromium (ztk get --help)
       ztk sdk install|path|env                            the SDK of libztk for C, Go, and Rust (ztk sdk --help)
       ztk --android [--device SERIAL] [--yes] main.tcl [files]   run as an app on an Android emulator or device, with its log here
       ztk --ios [--device NAME] [--yes] main.tcl [files]         on macOS: run as an app in the iOS Simulator, with its output here
       ztk --ios [--device NAME] [--yes] run [ARG...]             the same with the project of this folder; ztk run --ios [ARG...] too
       ztk [flags] code claude [options] [-- claude-arg ...]   (Claude Code in the harness of ztcl)
       ztk [flags] top PID|ADDRESS                         the observe panel of a program that runs with --observe
       ztk run [FOLDER] [flags] [ARG...]                   run the project of FOLDER or of this folder (ztcl.project), with its capabilities
       ztk test [--allow NAMES] [FILE...]                  run the tests of the project of this folder headless, with tcltest
       ztk direct list                                     list the screens and the input devices for --direct, with a command for each screen
  --headless               use the headless backend and the CPU renderer; on Linux, the apps with the same
                           folder in ZTK_HEADLESS_DISPLAY share one display: selections, send, and winfo interps
  --mcp                    run the script headless, then serve the MCP tools of ztk::debug on stdin and stdout
  --mcp-window             show the window (empty with no script) and serve the same tools on stdin and stdout
  --observe[=ADDRESS]      serve the observe panel (ztk top) on a local socket of the user
  --cpu                    use the CPU renderer on Wayland
  --net POLICY             the network policy of socket: loopback (the default), any, or allow=LIST of hosts, ranges, and ports
  --exit-after-frames N    exit with status 0 after N frames; an idle window draws again after each second of the clock
  --screenshot FILE.png    with --headless: write the last frame at the exit, also at `exit`; with no --exit-after-frames, the run ends after 60 s of the clock with no change
  --time MS               with --headless: draw the first frame, then move the clock to MS
  --clock virtual|real    with --headless: the clock of the timers. real (the default) waits, as in a window; virtual (the default of --screenshot, --exit-after-frames, --time, and --mcp) fires each timer at once
  --scale N                with --headless or --direct: the scale of the window (--direct: from the size of the display by default)
  --touch                  with --headless: a touch screen (tk touchscreen gives 1)
  --fake-native ios|android  with --headless: fake native views in ztk::ios or ztk::android, for tests
  --look NAME              with --headless: the look of a platform: linux (the default), windows, or macos
  --size WxH               with --headless: the size of the screen and of the window of .
  --direct                 needs --direct-unsafe-test-device (the VT is not fully owned yet)
  --direct-unsafe-test-device  with --direct: run on a device that is free to lose its console
  --fb DEVICE              with --direct: the framebuffer (default /dev/fb0)
  --rotate 0|90|180|270    with --direct: the rotation of the panel
  --touch-debounce MS      with --direct: the debounce time of a touch panel (default: 150 for a panel with one touch, 0 for multitouch)
  --touch-rotate 0|90|180|270  with --direct: the turn of the touch panel against the display, added to --rotate (for a touch layer mounted turned)
  --tty DEVICE             with --direct: the VT, for example /dev/tty1 (default: the terminal of the input), or none to leave the VT to another ztk on another screen
  --input DEVICE           with --direct: an input device, as /dev/input/event3 or a link in /dev/input/by-id; give it again for more (default: all of them)
  --output NAME            with --direct: auto (kms, else framebuffer), kms, framebuffer, or vulkan (not available yet)
  --renderer NAME          with --direct: cpu or auto (the CPU renderer), or vulkan (draw on the GPU and read the pixels back; the CPU renderer draws when Vulkan cannot start)
  --connector NAME         with --direct: the display for kms, as HDMI-A-1 or DSI-2 (default: the first connected)
  --splash ART             with --direct: the splash at the start: lamplighter (the default), none, or a PNG or SVG file
  --frame-clock NAME       with --direct and kms: vblank (start each frame just before the blank that shows it) or timer
  --dark                   the dark color scheme
  --theme NAME             the look: ember (the default), modern, classic, or another name of ztk::style themes
  --windowingsystem NAME   the result of tk windowingsystem: x11, win32, aqua, or ztk
  --allow a,b              more capabilities of ztcl, with the names of the ztcl runner (file, channels, and clock are on), and the grants hotkey, webview, and chromium of ztk
  --root DIR               the folder of the file commands (default: the paths of the host)
  --threads N           the most threads at one time at the level interp (default: 256)
  --threads-process N   the most threads at the level process (default: 32)
  --threads-vm N        the most threads at the level vm (default: 4)
  --thread-compute N    the compute limit of one thread
  --thread-mem BYTES    the memory limit of one thread
  --threads-compute N   the compute limit of all threads
  --threads-mem BYTES   the memory limit of all threads
  --tcl 8.6|9.0|9.1        the Tcl and Tk release that the script follows (default 9.1, or ZTCL_TCL)
  --device SERIAL          with --android: the device (default: ANDROID_SERIAL, or the one device of adb devices)
  --device NAME            with --ios: the simulator, a name or a UDID (default: ZTK_IOS_SIMULATOR, a booted iPhone, or the newest iPhone)
  version, --version       print the version, the Tcl release, the target, the build mode, and the commit
  --help, -h               print this text
  -name NAME               the name of the app (tk appname) and of the class of ".", as in wish
  -geometry GEOMETRY       the geometry of ".", as in wish
  -encoding NAME FILE      read the script FILE in the encoding NAME, as in wish
  -help                    print the options of Tk's command line and stop, as wish does
  -WORD [ARG...]           another word with one dash: no script, and the words go to $argv, as in wish
```

## ztk bundle

`ztk bundle` makes an app for Linux, macOS, Windows, Android, or iOS from a script and its files. An Android app has the ztk runtime of `zig build android` ([Android](platforms/android/README.md)), and an iOS app has the ztk program of `zig build runtimes` ([iOS](platforms/ios/README.md)).

```text
usage: ztk bundle -o Name.app [--target T] [options] main.tcl [file or folder ...]
       ztk bundle -o app [--target T] [--runner FILE] [--allow CAPS] main.tcl [file or folder ...]
       ztk bundle [-o app] [--target T] [options]   (in a folder with a ztcl.project)
       ztk bundle --target web -o Name.zip [--force] [--serve] main.tcl [file or folder ...]
       ztk bundle --target web --check main.tcl [file or folder ...]
  -o FILE           with .app: a macOS app folder (with --target, x86_64-macos or
                    aarch64-macos), or an iOS app folder (--target aarch64-ios,
                    aarch64-ios-simulator, or x86_64-ios-simulator); without .app:
                    one program file with the app in it
  --target T        the target of one program file: x86_64-linux, aarch64-linux,
                    x86_64-macos, aarch64-macos, x86_64-windows
                    (default: this computer), or wasm: one ztk.wasm for the
                    web with the app inside (-o app.wasm)
  --target web     with -o Name.zip: the check below, then a zip with the
                    folder Name/ that a web server serves as it is:
                    Name.wasm, index.html, main.js, ztk.js, webgpu.js,
                    fonts/, the icon of --icon (.png or .svg), and
                    README.txt; ztk.js and the fonts come from the
                    web build: web/ next to ztk, the folder of
                    --runner, or the runtime web (ztk runtime), which
                    downloads as the other runtimes do. With a
                    finding it writes no zip.
  --force           with --target web: write the zip with the findings
  --serve           with --target web: then serve the folder of the zip on
                    127.0.0.1, open it in the browser, and print the
                    console of the page here, until Ctrl-C
  --port N          the port of --serve (default 8000; a free one when
                    8000 is in use, and with 0)
  --no-open         with --serve: print the URL and open no browser
  --target web --check  check the app for the web build: a scan of the
                    scripts and a headless run of a few seconds with
                    what a page has; it prints each finding with its
                    file, its line, and the fix (docs/web-port.md), and
                    exits with 1 when it finds something
  --name NAME        the name of the app (default: the name of -o)
  --id ID            the bundle identifier (default: org.ztk.NAME)
  --version V        the version (default: 1.0)
  --icon FILE       the icon: a square PNG of 1024 pixels or less, or an SVG
                    drawn at each size (a Windows program: also a .ico, and a
                    .png of 256 pixels or less; an iOS app: 1024
                    pixels, put on white, compiled with actool of Xcode; an
                    Android app: a legacy icon and an adaptive one)
  --allow CAPS       the capabilities of the app, as for ztk --allow
                    (mic adds the permission of the microphone:
                    NSMicrophoneUsageDescription, RECORD_AUDIO)
  --tcl 8.6|9.0|9.1  the Tcl and Tk release of the app (default: 9.1)
  --threads N        the limit of threads of the app, as for ztk; each other
                    limit flag of threads of ztk --help goes to the app too
  --menu-bar-only    no Dock icon (LSUIElement), for an app with a tray
  --background audio the sound of ztcl::audio goes on in the background, with
                    --allow audio: UIBackgroundModes audio on iOS, a
                    foreground service of mediaPlayback on Android; also
                    from targets {ios {background audio}} of the project
  --url-scheme NAME  a URL scheme of the app, such as cards for cards://...;
                    a link opens the app with <<OpenURL>> (macOS, iOS,
                    Android; one flag for each scheme)
  --file-type EXT    a file extension of the app; the system opens such a
                    file with the app, with <<OpenFile>> (macOS, iOS,
                    Android; one flag for each type)
  --runner FILE      the ztk program to copy (default: this program, or for one
                    program file of another target lib/ztk/runtime/T/ next to it)
  --desktop          with one program file of a Linux target: also write NAME.desktop
                    and NAME.png (from --icon, 256 pixels) next to it
  --yes              download a missing runtime of the target with no question
                     (`ztk runtime`; ZTK_RUNTIME_DOWNLOAD=1 does the same)
  --offline          download no runtime: use only the runtimes on this computer
  --no-sign          leave the app folder unsigned (default: an ad hoc signature
                    with the JIT entitlement, from codesign on macOS)
  --mac-identity ID  sign a Mac app with this identity of codesign, such as
                    "Developer ID Application: NAME (TEAM)", with the hardened
                    runtime, a secure timestamp, and the JIT entitlement
                    (default: ZTK_MAC_SIGN_IDENTITY)
  --notarize PROFILE after --mac-identity: send the app to Apple with xcrun
                    notarytool and this keychain profile, wait, and staple
                    the ticket (xcrun notarytool store-credentials PROFILE)
  --sign-dry-run     print the commands of --mac-identity and --notarize and
                    run none, on any host; the app folder stays unsigned
  --console          a Windows program with a console window (default: the GUI
                    subsystem, with the console of the terminal that starts it)
  --sign-cert FILE   sign a Windows program (Authenticode) or an Android app (APK
                    v2): a PEM file with the certificate of the signer first,
                    then the rest of its chain
  --sign-key FILE    the private key of that certificate: a PEM file with no
                    password, with a P-256, P-384, or RSA key

  -o Name.ipa        an iOS app for a device (--target aarch64-ios), signed with
                    --ios-identity and --ios-profile
  --ios-plist FILE   keys to add to the Info.plist of an iOS app, such as the
                    usage text of a permission (a plist in XML)
  --documents       the Files app shows the folder Documents of an iOS app
                    (tk documents), and the file commands reach it
  --ios-privacy FILE the privacy manifest of an iOS app (default: one that
                    declares the file timestamps of the app container)
  --ios-identity ID  the code signing identity of an iOS app for a device, as
                    codesign names it (default: ZTK_IOS_SIGN_IDENTITY)
  --ios-profile FILE the provisioning profile of that app (default: ZTK_IOS_PROFILE)
  -o Name.apk        an Android app, with --target aarch64-linux-android or
                    x86_64-linux-android: the ztk runtime libztk.so of
                    lib/ztk/runtime/TARGET/ (or --runner) and the scripts;
                    signed with --sign-cert and --sign-key, or with the
                    debug key of this computer (made at the first use)
  --version-code N   the version code of an Android app (default: 1)

A program file of ztk bundle reads no flag of ztk: each word after the
program goes to the script. The app reads these environment variables:
  ZTK_HEADLESS=1     the headless backend, with no window or display, for
                    the tests and the pictures of an app
  ZTK_NO_ANIMATION=1 each transition and animation shows its end at once
  ZTK_POPUPS=0       menus and lists draw in the window, not in a popup
                    surface, so a snapshot of the window shows them
  ZTK_FILE_DIALOGS=0 with the headless backend, the file dialogs are those
                    that ztk draws, as with Tk on X11, in place of the fake
                    dialog that cancels at once
  ZTK_RENDERER=R     the output: cpu, vulkan, or auto on Wayland; cpu,
                    d3d12, or warp on Windows
  ZTK_FRAME_STATS=1  the time of each stage of a frame, on stderr at the exit
  ZTK_SLOW_FRAME=0   no line on stderr for a frame over 100 ms
  ZTK_RECORD=0       each widget paints each frame, with no picture of
                    its last paint
```

## ztk runtime

`ztk runtime` downloads, checks, and lists the runtimes that `ztk bundle --target`, `ztk --ios`, and `ztk --android` put in an app: the cache, the check of the signature, and the flags for CI are in [Runtimes](runtimes.md).

```text
usage: ztk runtime list
       ztk runtime install [--yes] TARGET...|all
       ztk runtime update [--yes]
       ztk runtime remove TARGET...|all
       ztk runtime prune
       ztk runtime path TARGET

The runtime of a target is the program of ztk that `ztk bundle --target`,
`ztk --ios`, and `ztk --android` put in an app. `install` downloads it from
the release of this version of ztk on GitHub, checks the signature of the
release and the SHA-256 of the file, and keeps it in the cache of the user.
`install` and `update` ask no question, so --yes has no effect for them:
they accept it for scripts that give it to each command of ztk.
An upgrade of ztk keeps the runtimes of the old version: `list` shows
them as outdated, `update` gets the runtimes of this version in their
place, and `prune` removes them.

Targets: x86_64-linux aarch64-linux x86_64-macos aarch64-macos
         x86_64-windows aarch64-ios aarch64-ios-simulator
         x86_64-ios-simulator aarch64-linux-android x86_64-linux-android
         web (the web build of ztk bundle --target web)

Environment:
  ZTK_RUNTIME_DOWNLOAD=1  download a missing runtime in `ztk bundle`, `ztk --ios`,
                          and `ztk --android` with no question, as --yes does
  ZTK_RUNTIME_URL=URL     the folder of the release, in place of GitHub

More: https://beetlebug.org/ztk/runtimes/
```

## ztk get

`ztk get` downloads, checks, and lists the packages of ztk, such as the Chromium engine of `ztk::webview`: the cache and the checks are in [Runtimes](runtimes.md#packages).

```text
usage: ztk get NAME[@VERSION] [--pre]
       ztk get list
       ztk get update [NAME]
       ztk get remove NAME[@VERSION]
       ztk get path NAME

A package is a large part of ztk that the program does not hold, such as
the Chromium engine of ztk::webview. `ztk get NAME` downloads the newest
release of the package for this computer from its repository on GitHub,
checks the signature of the release and the SHA-256 of the file, and
keeps it in the cache of the user, one folder for each version. With
--pre, a pre-release counts as the newest release.

Packages:
  chromium   the Chromium engine of ztk::webview (CEF)

Environment:
  ZTK_PACKAGE_URL=URL   the folder of the release, in place of GitHub

More: https://beetlebug.org/ztk/runtimes/#packages
```

## ztk sdk

`ztk sdk` downloads the SDK of libztk that a program in C, Go, or Rust links, and gives its folder to go, cargo, cc, and pkg-config: the steps are in [The Zig API, and Go and Rust](zig-api.md).

```text
usage: ztk sdk install
       ztk sdk path
       ztk sdk env [-shell sh|pwsh|cmd]

The SDK of libztk links a program in C, Go, or Rust with ztk: the
libraries, the headers, ztk.pc of pkg-config, and the Rust binding.
`install` downloads the SDK of this version of ztk and of this computer
from the release on GitHub, checks the signature of the release and the
SHA-256 of the SDK, and keeps it in the cache of the user. Nothing
compiles. `env` prints the lines of the shell for go, cargo, and cc:

  eval "$(ztk sdk env)"                       sh, bash, zsh
  ztk sdk env -shell pwsh | Invoke-Expression PowerShell

Environment:
  ZTK_RUNTIME_URL=URL  the folder of the release, in place of GitHub

More: https://beetlebug.org/ztk/zig-api/
```
