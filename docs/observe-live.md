# The observe panel, live

This is the window panel that `ztk observe` is to open, as a ztk app in WebAssembly. It runs live on a page of its own that it fills: click the picture. **The data is made up:** the app reads no program, and `data.tcl` makes up a program with values that move. The panel is a model for the design. In a terminal, [`ztk top`](observe.md) shows a real app today.

<!-- app: observe; size: 1100x700 -->

In the live panel, click a view at the left, open a row in the detail pane, or press Ctrl-K for the palette. The pause button stops the values, and the timeline at the bottom goes back in time.

The app is the folder [`examples/observe-mock`](https://github.com/beetlebugorg/ztk/tree/main/examples/observe-mock): three files of Tcl with about 2,600 lines, and a style sheet. The site build makes one WebAssembly file of it with `ztk bundle --target wasm` ([One file with the app inside](web.md#one-file-with-the-app-inside)). The same folder runs on the desktop:

```sh
ztk examples/observe-mock/main.tcl
```

On a screen narrower than 760 pixels, the page of the app shows the picture in place of the app: the panel needs a window 760 pixels wide.
