# platform: windows, input, and the operating system

This folder connects ztk to a system. A backend opens windows, turns the input of the system into events, gives the time, and shows the frames. It also has the services of the desktop, such as the clipboard, the menus, the file dialogs, and the screen reader.

The rest of ztk sees only `platform.zig`. It has the type `Platform`: a pointer and a table of functions. Only the root files, such as `src/main.zig` and `src/backend.zig`, choose a backend.

## How it works

The path of a click on Wayland:

1. The compositor sends a message on its socket. `wayland.zig` reads it, and `onPointer` puts an `Event` of the kind `button` in a list. The types of the events are in `src/base/event.zig`.
2. The loop of the app calls `Platform.poll`, and `vPoll` gives the list.
3. `App.handleEvent` (`src/app.zig`) finds the toplevel of the window. `src/dispatch.zig` finds the widget under the pointer, and `src/bind.zig` runs its bindings.
4. A binding changes a widget, and the app calls `requestFrame`. The backend answers with a `frame` event at the next refresh of the screen.
5. The app paints and gives the frame to the `Target` of the window. On Wayland, `drawFrame` calls [a renderer](../render/README.md) and commits a buffer.

A native service has the same form in the other direction: a command such as `tk_getOpenFile` calls a function of the table, for example `fileDialog`.

## The systems

Many files are still at the top of this folder. The [target layout](../../docs/dev/architecture.md) has a folder for each system.

| System | Start here | Its other parts |
|---|---|---|
| Tests and `--headless` | `headless.zig` | `headless_native.zig` (fake phone views), `hdisplay.zig` (a display that apps share) |
| Linux, Wayland | `wayland.zig` | `wl/`: the wire protocol, the key map, the title bar, GPU buffers |
| Linux, X11 | `x11.zig` | `linux/xft.zig` (font settings), `linux/xcursor.zig` |
| Linux desktop services | `dbus.zig` | `portal.zig` (dialogs and settings), `atspi.zig` (screen readers), `sni.zig` and `dbusmenu.zig` (tray), `shortcuts.zig`, `launcher.zig` |
| Linux with no display server | `direct.zig` | `kms.zig` and `fbdev.zig` (screen), `evdev.zig` and `touch.zig` (input), `console.zig` |
| Windows | `windows.zig` | `win32.zig` (declarations), `win*.zig` (one service each), `dwrite.zig` (text), `tsf.zig` (input methods) |
| macOS | `macos/appkit.zig` | `macos/`: menus, dialogs, tray, input methods, text |
| iOS | `ios/uikit.zig` | `ios/views/` (native views), and `apple/`, which macOS shares |
| Android | `android.zig` | `android/`: the keyboard, the sensors, and `android/views/` |

The browser build has its root in `src/web.zig`. It uses the headless backend, and the page gives the input and the clock.

## Where to look

| To change | Open |
|---|---|
| A service that the core can call | `VTable` in `platform.zig`, then each backend that has it, then its command in `src/` |
| The start of the program and the choice of a backend | `src/main.zig` for `ztk`, `src/backend.zig` for the libraries |
| A key with a wrong name | `wl/xkb.zig`, `keymap.zig`, `winkeys.zig`, `macos/mackeys.zig`, or `android_keys.zig` |
| Installed fonts on Linux | `linux/fonts.zig` |
| The clock or the input of a test | `headless.zig` |

## What to watch out for

- Many functions of the table are optional. Null means that the system does not have the service, and the core uses its own form or gives an error. Test for null, or use the `has...` function.
- Positions and sizes are logical pixels. A backend divides device pixels by the scale of the window.
- The text of a `commit` or `preedit` event belongs to the backend until the next `poll`. Copy it when it must live longer.
- A binding can destroy the window of an event that waits. `App.handleEvent` finds the toplevel with `topOfWindow`, which only compares the `Window` pointer, and drops the event of a window that is gone. Do not read through the pointer before that.
- Callbacks can come on another thread. Android runs ztk on a thread of its own, and each callback of the system writes one command to a pipe. Wayland reads the pointer on an input thread, which puts its events in the list of the backend under a lock.
- The Wayland backend has its own client of the wire protocol and links no library, so it runs in a static program. Do not add a library to a Linux backend.
- `--direct` owns the screen and the console. Do not run it on a desktop session. `console.zig` checks that the virtual terminal is free, and it gives the text console back on each way out.
- The code of one system stays behind `platform.zig`. The root files import it behind a check of the target.

## How to test it

`zig build test` runs the tests that the host can run. A filter such as `headless`, `wayland`, `x11`, `direct`, `evdev`, `portal`, or `appkit` selects one part. The tests that open a real window run only with `ZTK_TEST_WINDOWS=1`: the filter `windows` on Windows, with hidden windows, and the window tests of `appkit` on macOS.

The scripts of `tests/` run the real backends, on a private server where they can:

| System | Scripts |
|---|---|
| Wayland | `tests/wayland-*.sh`, such as `wayland-input.sh` |
| X11 | `tests/x11-*.sh`, such as `x11-input.sh` |
| D-Bus services | `tests/dbus.sh`, `tests/tray-linux.sh`, `tests/systray-x11.sh` |
| iOS Simulator | `tests/ios-*.sh`, such as `ios-sim.sh` |
| Android | `tests/android-*.sh`, such as `android-app.sh` |

The top of each script names the tools that it needs.

## More

- Users: [Linux](https://beetlebug.org/ztk/platforms/linux/), [macOS](https://beetlebug.org/ztk/platforms/macos/), [Windows](https://beetlebug.org/ztk/platforms/windows/), [iOS](https://beetlebug.org/ztk/platforms/ios/), [Android](https://beetlebug.org/ztk/platforms/android/)
- Design: [macOS](../../docs/dev/macos.md), [Windows](../../docs/dev/windows.md), [iOS](../../docs/dev/ios.md), [Android](../../docs/dev/android.md), [the GPU with no display server](../../docs/dev/direct-gpu.md)
- [Menus on each platform](../../docs/dev/menus.md) and [the features of the desktops](../../docs/dev/platform-features.md)
