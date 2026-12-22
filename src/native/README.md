# native: the real views of a phone, from Tcl

This folder has the commands `ztk::ios::` and `ztk::android::`. With them a script makes real UIKit or Android views: a navigation bar, a list, a switch, an alert. Tk widgets are different. ztk draws those itself, and they are the same on each system.

The folder has two layers. `command.zig` is a small bridge that passes words to the backend. The classes that a script uses are Tcl files in `ios/`. Android loads the same files, with `ztk::ios` replaced by `ztk::android` in the text.

## How it works

The path of a tap on a native button:

1. The script calls `$screen add button -text Save -command save`. `add` in `ios/container.tcl` makes an object of the class `Button` (`ios/controls.tcl`).
2. The constructor in `ios/object.tcl` runs `ztk::ios::_view new button`. `cmdView` in `command.zig` gives the words to `Platform.native`, and the backend makes the view and returns its handle, a number.
3. The user taps. The backend queues a `native` event with the handle.
4. `App.handleEvent` calls `handleEvent` in `command.zig` through the hook `on_native`. It runs `ztk::ios::_event HANDLE action`. That proc finds the object and runs `save` with the object appended.

A list works the other way too. When UIKit needs a row, the backend calls `answer` in `command.zig`, which runs `ztk::ios::_query` and returns the result of the method at once.

## Where to look

| To change | Open |
|---|---|
| An option or a method that a script sees | The class in `ios/*.tcl` |
| A new kind of view or a property | `src/platform/ios/views/` and `src/platform/android/views/`, then the class |
| A new Tcl file | The list `ios_library` in `command.zig`. The order matters: a file uses the classes before it |
| The fake views for tests on a desktop | `src/platform/headless_native.zig` |

## What to watch out for

- The files in `ios/` also run on Android. A view that only one system has must be left out at run time, as `container.tcl` does for a kind with no class.
- The namespace exists only when the backend has native views. A script checks `namespace exists ztk::ios` first.
- An error in one of these Tcl files stops the program at the start: `register` panics when a file fails.
- A `-command` can destroy its own object. In the method `_event` of `ios/object.tcl` the callback is the last step. Keep it last.
- A question to the script runs while UIKit or Android waits for the answer. Keep the methods of a list short.
- A path of a picked file has one form for the script and another for the host. `command.zig` converts it with `src/scriptpaths.zig`.

## How to test it

```sh
zig build test -Dtest-filter=native
tests/fake-native.sh
```

`src/tests/native_views.zig` and `tests/fake-native.sh` use the fake views and need no phone. The script needs a build and runs `ztk --headless --fake-native` for `ios` and for `android`. `tests/ios-native.sh` runs in the iOS Simulator, and `tests/android-native.sh` on an emulator or a device.

## More

- For users: [`ztk::ios`](https://beetlebug.org/ztk/commands/ios/) and [`ztk::android`](https://beetlebug.org/ztk/commands/android/)
- [The design of the native UI on phones](../../docs/dev/native-mobile-ui.md)
