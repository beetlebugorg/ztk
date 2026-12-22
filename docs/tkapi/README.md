# The Tk C API

These pages are a reference of the C API of Tk, the functions of `tk.h`, for a program that embeds Tk and for an extension. Each function has its signature, what it does, the owner of the memory, its errors, the releases of Tk that have it, and an example. A user of Tk and a user of [libztk](../python-tkinter.md) read the same pages. The C API of ztk itself, `ztk.h`, is on [its own page](../zig-api.md).

Each example is a whole program. `tools/tkapi-check.tcl` builds it with the headers of Tcl and Tk 8.6, runs it on Tk in a private Xvfb and on libztk with the headless backend, and checks that each output is the output on the page:

```sh
zig build libztk -Dtcl-api=8.6 --prefix /tmp/libztk
LIBZTK=/tmp/libztk/lib tclsh tools/tkapi-check.tcl
```

With `TK9` and `TCL9`, a built source tree or an installed prefix of Tk and Tcl 9, it also builds each example for Tk 9.1. An example with the tag `tk9` uses functions that only Tk 9 has, and it builds only for Tk 9.1.

A function has one of these tags when libztk is not the same as Tk:

- **ztk extension**: a function or a flag that only libztk has.
- **differs**: the same function with a different behavior in libztk, with the difference.
- **not in libztk yet**: a function of Tk that libztk does not have. Its example runs only on Tk.

The pages:

- [Start Tk](start.md): `Tk_Init`, `Tk_MainWindow`, `Tk_GetNumMainWindows`, `Tk_CreateWindow`, and `Tk_MainLoop`.
- [Windows and events](windows.md): `Tk_NameToWindow`, the names and the size of a window, `Tk_GeometryRequest`, and the event handlers.
- [Bindings and generic handlers](bind.md): a table of bindings, and the handlers of each X event.
- [Option tables](options.md): `Tk_OptionSpec`, `Tk_InitOptions`, `Tk_SetOptions`, and the values of options.
- [Values of options](values.md): distances, colors, reliefs, anchors, justifications, and uids.
- [Fonts](fonts.md): `Tk_GetFont`, the metrics of a font, and the width of text.
- [Text layout](layout.md): `Tk_ComputeTextLayout`, the box and the index of a character, and the draw of a layout.
- [Images in a widget](images.md): `Tk_GetImage`, the change proc of an image, and `Tk_RedrawImage`.
- [Photo images](photo.md): `Tk_FindPhoto`, the size of a photo, and the put and the get of its pixels.
- [Image types and photo formats](imagetypes.md): `Tk_CreateImageType`, `Tk_ImageChanged`, and `Tk_CreatePhotoImageFormat`.
- [Selection, clipboard, atoms, and grab](selection.md): `Tk_OwnSelection`, `Tk_GetSelection`, the clipboard, `Tk_InternAtom`, and `Tk_Grab`.
- [Geometry managers and window maps](geometry.md): `Tk_ManageGeometry`, the map, the move, and the resize of a window, and `Tk_MaintainGeometry`.
- [Window attributes](attributes.md): the class, the X attributes, the visual, and the colormap of a window, and `Tk_SetAppName`.
- [3D borders and drawing](borders.md): `Tk_Get3DBorder`, its colors and GCs, and the rectangles, polygons, and bevels of a relief.
- [Colors, GCs, and pixmaps](colors.md): the colors of a value, `Tk_GetGC`, and `Tk_GetPixmap`.
- [Bitmaps and cursors](cursors.md): `Tk_DefineBitmap`, `Tk_GetBitmap`, `Tk_GetCursor`, and `Tk_DefineCursor`.
- [Canvas item types](canvas-items.md): `Tk_CreateItemType`, the coordinates of a canvas, the redraw, the tags, and the outline of an item.
- [Canvas PostScript](canvas-postscript.md): a path, a font, a stipple, and a bitmap in PostScript, and `Tk_CreateSmoothMethod`.
- [PostScript of images](postscript.md): the `Tk_Postscript` functions of the postscript proc of an image type.
- [Configuration specs](configspec.md): `Tk_ConfigureWidget`, `Tk_ConfigureInfo`, `Tk_ConfigureValue`, and `Tk_FreeOptions` of the old `Tk_ConfigSpec` tables.
- [More values](values-more.md): the object forms of anchors and justifications, cap and join styles, dashes, screen distances, and scroll words.
- [Functions of Tk 9](tk9.md): the functions that Tk 9.0 added, such as `Tk_NewWindowObj`, `Tk_SendVirtualEvent`, the menubars, text in context, and photo formats with metadata.
- [Option database](optiondb.md): `Tk_AddOption`, `Tk_GetOption`, `Tk_DeleteOptionTable`, and the restore and free of saved options.
- [Events](events.md): `Tk_BindEvent`, `Tk_HandleEvent`, `Tk_QueueWindowEvent`, `Tk_RestrictEvents`, and the rest of the bindings and handlers.
- [More window functions](windows-more.md): make, find, stack, and move windows, the grid, the X error handlers, and the inactive time.
- [Font objects](fonts-obj.md): `Tk_AllocFontFromObj`, `Tk_GetFontFromObj`, `Tk_FreeFontFromObj`, and `Tk_FontId`.
- [Styles and elements](styles.md): the style engines, their elements, and the styles of `Tk_GetStyle`.
- [Main program and console](main.md): `Tk_MainEx`, `Tk_ParseArgv`, `Tk_SafeInit`, the console window, and the old forms of the photo functions.
