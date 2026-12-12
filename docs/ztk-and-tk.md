# What ztk adds to Tk

ztk runs your Tk scripts. It also gives them more places to run and more to draw with: phones, Wayland, the web, a GPU renderer, new themes, and a canvas for editors. This page lists what ztk adds, and where to read about each part.

| Feature | ztk | Where to read |
|---|---|---|
| Build and bundle | One command makes an app for Linux, macOS, Windows, iOS, Android, or the web, from a project file | [Run a project](projects.md), [Runtimes](runtimes.md) |
| iOS and Android | Apps with the native views of UIKit and of Android, and the Tk widgets | [iOS](platforms/ios/README.md), [Android](platforms/android/README.md) |
| Wayland | Its own Wayland client, with fractional scale, Vulkan, and the portals of the desktop | [Linux features](platforms/linux/features.md) |
| Themes | Ember, the default, and Modern, with light and dark, as stylesheets | [Themes](themes.md), [Design: Ember](design.md) |
| GPU rendering | Metal, Direct3D 12, Vulkan, WebGPU, and WebGL 2, with a CPU renderer as the fallback | [Install](install.md), [On the web](web.md), [`ztk::draw`](commands/draw.md) |
| The canvas | Scenes, snaps, rulers, layers, paths, a history, and SVG and PDF export | [`ztk::scene`](commands/scene.md), [`canvas`](reference/canvas.tcl), [`ztk::canvas`](reference/ztk-canvas.tcl) |
| The web | The same script in a browser, as WebAssembly | [On the web](web.md), [Put an app on the web](web-port.md) |
| Go and Rust | The same bindings for a native program or a WebAssembly module | [Apps in Rust, Go, C, or JavaScript](other-languages/README.md), [The Zig API, and Go and Rust](zig-api.md) |

## Your Tk code runs

ztk follows the manual pages of Tk and the behavior of `wish`, and it runs the test suites of Tk to show it. In the run of 2026-12-12 at commit `9a240435`, 8,961 of the 8,973 tests of Tk 8.6.16 that apply to ztk pass, and 10,451 of the 10,683 tests of Tk 9.1.0 that apply pass. [Compatibility](compatibility.md) has each area and each file, and [Differences from Tk](differences.md) has each known difference.

The bindings keep the names of Tk too. In Go, the package `tk` has each name of the package `ztk` as an alias, and in Rust the module `ztk::tk` does the same ([The names of Tk](zig-api.md)).

## Build and bundle for each platform

A project is a folder with a project file, `ztcl.project`, that names its first script, its files, and its capabilities. `ztk run` starts it, and `ztk bundle` makes the app. With `--target`, the same project becomes a Mac app, an iOS app, an Android APK, a Windows or Linux program, or a web folder ([Run a project](projects.md)). [Runtimes](runtimes.md) lists the targets.

## iOS and Android

ztk makes an app for the iPhone and the iPad, and for Android phones and tablets. A script can build its screens from the real views of each system, such as a navigation stack, lists, tabs, and alerts, and the Tk widgets of a desktop script work too ([iOS](platforms/ios/README.md), [Android](platforms/android/README.md)).

![A Settings screen of Android: the title Settings in the toolbar, a text field, a switch, and the buttons Save and About](site/shots/android-native-settings-light.png)

## Wayland

On Linux, ztk has its own client of Wayland and of X11, with no C library. On Wayland it has a window for each toplevel, the scale of the output, also fractional, rendering with Vulkan, input methods, drags with other apps, the tray, and the dark mode and accent color of the desktop ([Linux features](platforms/linux/features.md)). The `ztk` program for Linux is one static file ([Linux](platforms/linux/README.md)).

![A ztk window with the title bar that ztk draws on a Wayland desktop](site/shots/linux-csd-light.png)

## The Ember and Modern themes

A theme of ztk is a stylesheet, so the same widgets and the same code take a new look with one line. Ember is the default: warm paper, white controls, and a green default button. Modern has round corners and an accent color. Each theme has a light and a dark form, and the classic look of Tk is a theme too ([Themes](themes.md), [Design: Ember](design.md)).

![The settings window in Ember: white controls on warm paper and a green Save button](site/shots/theme-ember-light.png)

![The settings window in the modern theme: round corners and a blue accent](site/shots/theme-modern-light.png)

## GPU rendering and the drawing API

Each platform draws with its graphics hardware: Metal on macOS and iOS, Direct3D 12 on Windows, Vulkan on Wayland and Android, and WebGPU or WebGL 2 in a browser. When the GPU does not start, the CPU renderer of ztk draws the frame ([Install](install.md), [On the web](web.md)).

`ztk::draw` makes named pictures from fills and strokes of paths, rects, texts, and images. The GPU draws a picture again with no new work after a move, a scroll, or a transform, and a canvas item of the type `picture` shows it ([`ztk::draw`](commands/draw.md)).

## The new canvas: scenes, snaps, and rulers

Each script of the Tk canvas runs as before, and the canvas has more:

- `ztk::scene` draws a backdrop once and gives each animation a frame rate and an end, so a still scene draws no frame ([`ztk::scene`](commands/scene.md)).
- `canvas snap` gives the best snap of a point to the items near it, and `canvas layer`, `canvas path`, `canvas history`, and `canvas view` give layers, paths, undo, and a zoom of the view. `canvas svg` and `canvas pdf` export the drawing ([`canvas`](reference/canvas.tcl)).
- `ztk::canvas` gives a canvas the tools of an editor: a selection, handles that scale it, a marquee, rulers, and a drag with snap ([`ztk::canvas`](reference/ztk-canvas.tcl)).

## WebAssembly and the web

The same Tk script runs in a browser as WebAssembly. Each example on the [front page](https://beetlebug.org/ztk/) runs live, and the [playground](https://beetlebug.org/ztk/play/index.html) lets you edit a script ([On the web](web.md)). `ztk bundle --target web` makes the folder of an app ([Put an app on the web](web-port.md)).

## The same Go and Rust bindings, native or WebAssembly

A ztk window does not need an app in Tcl. An app in Go or Rust can make the widgets and get the events as a native program that links libztk, or as a WebAssembly module that ztk runs. In both ways the window is a native ztk window, with the same widgets and the same renderer ([Apps in Rust, Go, C, or JavaScript](other-languages/README.md)).
