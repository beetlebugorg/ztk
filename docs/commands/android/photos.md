# `ztk::android::photos`

Shows the photo picker of Android over the app, and gives its object at once. The script gets copies of the photos and the videos that the user picks.

| Light | Dark |
|---|---|
| ![The photo picker of Android over a screen Album: the tabs Photos and Albums, a note on private access to the photos, three photos with the first one checked, and the buttons Preview and Done](../../site/shots/android-native-photos-light.png) | ![The same picker in the dark mode of Android](../../site/shots/android-native-photos-dark.png) |

The pictures show [`examples/android-photos.tcl`](../../../examples/android-photos.tcl).

## Synopsis

```tcl
ztk::android::photos ?-limit COUNT? ?-filter images|videos|any? ?-format png|original? ?-command SCRIPT?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-limit` | count | `1` | The most items that the user can pick. `0` is the most that the picker of the system allows. |
| `-filter` | `images`, `videos`, `any` | `images` | The kind of items that the picker shows. |
| `-format` | `png`, `original` | `png` | The files of the photos. `png` writes each photo as PNG, which `image create photo` reads. `original` copies the file, such as a JPEG, for an upload or a copy with no change. |
| `-command` | script | empty | Runs at the global level when the picker closes, with the list of the paths of the picked files appended. The list is empty when the user cancels. |
| `invoke ?PATH ...?` | method | | Closes the picker as a pick of the files `PATH` does, or as Cancel does with no path. The files go through the same copy. |
| `destroy` | method | | Closes the picker. `-command` does not run. |

On Android 13 and later the picker is the photo picker of the system, so the app needs no permission: it gets only the items that the user picks. On Android 10 to 12 it is the picker of the documents of the type, and the first items up to `-limit` count.

When the user picks, the picker closes, and the app writes each item into the folder `ztk-photos` of the app data, with a new name, then runs `-command` and destroys the object:

- With `-format png`, a photo is a PNG file. `image create photo` of ztk reads PNG, GIF, and PPM, as Tk does, and no JPEG.
- With `-format original`, a photo is a copy of its file, with the extension of its type. A HEIC photo stays HEIC, and `image create photo` reads it on Android 11 and later.
- A video is a copy of its file.

The paths are paths of the file commands: in an app of `ztk bundle`, `/ztk-photos/NAME.png`. An item that fails to load is not in the list.

The files stay until the script deletes them, so delete each one when the app no longer needs it.

A photo of the camera is large, and its decode and its PNG take time on the main thread: a pick of many large photos makes the app wait.

## Return value

The command gives the object of the picker. `invoke` gives an empty string.

## Errors

| Error | When |
|---|---|
| `unknown option "-X": must be -command, -filter, -format, or -limit` | Another option. |
| `value for "-X" missing` | An option with no value. |
| `bad filter "FILTER": must be any, images, or videos` | `-filter` has another value. |
| `bad format "FORMAT": must be original or png` | `-format` has another value. |
| `expected a count but got "VALUE"` | `-limit` is no integer of 0 or more. |
| `no file "PATH"` | `invoke` with a path of no file. |
| `couldn't access "PATH": permission denied` | `invoke` with a path out of the root folder of the file commands. |
| `the picker has closed` | `invoke` after the user picked. |

## Platforms

| Platform | Works |
|---|---|
| Windows | No |
| macOS | No |
| Linux, Wayland | No |
| Linux, X11 | No |
| Web | No |
| iOS | Yes, as [`ztk::ios::photos`](../ios/photos.md). |
| Android | Yes |
| Headless | With `--fake-native android`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
ztk::android::photos -limit 4 -command {apply {{files} {
    foreach f $files { puts "[file tail $f]: [file size $f] bytes" }
}}}
```

## See also

- [`ztk::android`](README.md)
- [`ztk::android::alert`](alert.md)
- [`ztk::ios::photos`](../ios/photos.md)
- [Android features: native views of Android](../../platforms/android/features.md#native-views-of-android)
- [`examples/android-photos.tcl`](../../../examples/android-photos.tcl)
