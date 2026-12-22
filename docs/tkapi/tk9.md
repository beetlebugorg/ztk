# The Tk C API: functions of Tk 9

The functions that Tk 9.0 added to `tk.h`: window objects, distances as doubles, the masks of buttons, the defaults of the system, embedded windows, virtual events, menubars, the description of a font, text in context, the colors of a border, the highlight border, and photo formats with metadata. Tk 8.6 does not have them, so the example builds only with the headers and the libraries of Tk 9. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk tk9 -->
```c
#include <stdio.h>
#include <string.h>
#include <tk.h>

static int matchStr(Tcl_Interp *ip, Tcl_Obj *data, Tcl_Obj *fmt, Tcl_Obj *metaIn,
        int *w, int *h, Tcl_Obj *metaOut) {
    if (strcmp(Tcl_GetString(data), "dot") != 0) return 0;
    *w = 1; *h = 1;
    Tcl_DictObjPut(NULL, metaOut, Tcl_NewStringObj("comment", -1), Tcl_NewStringObj("one dot", -1));
    return 1;
}
static int readStr(Tcl_Interp *ip, Tcl_Obj *data, Tcl_Obj *fmt, Tcl_Obj *metaIn,
        Tk_PhotoHandle ph, int dx, int dy, int w, int h, int sx, int sy, Tcl_Obj *metaOut) {
    unsigned char px[4] = {255, 0, 0, 255};
    Tk_PhotoImageBlock b = {px, 1, 1, 4, 4, {0, 1, 2, 3}};
    return Tk_PhotoPutBlock(ip, ph, &b, dx, dy, 1, 1, TK_PHOTO_COMPOSITE_SET);
}
static Tk_PhotoImageFormatVersion3 dotFormat = {"dot", NULL, matchStr, NULL, readStr, NULL, NULL, NULL};

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Display *d = Tk_Display(top);

    Tcl_Obj *name = Tk_NewWindowObj(top);
    printf("window obj: %s\n", Tcl_GetString(name));

    double px;
    Tk_GetDoublePixelsFromObj(it, top, Tcl_NewStringObj("2.5", -1), &px);
    printf("double pixels: %g\n", px);
    int code = Tk_GetDoublePixelsFromObj(it, top, Tcl_NewStringObj("big", -1), &px);
    printf("bad distance: %d %s\n", code, Tcl_GetStringResult(it));
    Tcl_ResetResult(it);

    printf("button 1 mask: %#x, button 3 mask: %#x\n", Tk_GetButtonMask(1), Tk_GetButtonMask(3));
    printf("always show selection: %d\n", Tk_AlwaysShowSelection(top));

    Tcl_Obj *def = Tk_GetSystemDefault(top, "background", "Background");
    printf("system default: %s\n", def ? Tcl_GetString(def) : "NULL");

    Tcl_Eval(it, "frame .c -container 1; frame .u; pack .c .u; update");
    Tk_Window c = Tk_NameToWindow(it, ".c", top);
    printf("other window of a container alone: %s\n",
        Tk_GetOtherWindow(c) ? "set" : "NULL");

    Tcl_Eval(it, "bind . <<Hello>> {puts \"<<Hello>> data: %d\"}");
    Tk_SendVirtualEvent(top, "Hello", Tcl_NewStringObj("hi", -1));
    Tcl_Eval(it, "update");
    fflush(stdout);

    Tcl_Eval(it, "menu .m; .m add command -label File; menu .m2");
    Tk_SetWindowMenubar(it, top, NULL, ".m");
    Tk_SetWindowMenubar(it, top, ".m", ".m2");
    Tk_SetMainMenubar(it, top, ".m2");
    printf("menubars set\n");

    Tk_Font f = Tk_GetFont(it, top, "Courier 12");
    Tcl_Obj *desc = Tk_FontGetDescription(f);
    Tcl_Obj *size;
    Tcl_ListObjIndex(NULL, desc, 1, &size);
    printf("font description: a family and the size %s\n", Tcl_GetString(size));
    Tcl_DecrRefCount(desc);
    int len;
    int n = Tk_MeasureCharsInContext(f, "hello world", -1, 6, 5, 1000, 0, &len);
    printf("measure in context: %d bytes, width of world: %d\n", n, len == Tk_TextWidth(f, "world", 5));

    Tk_3DBorder bd = Tk_Get3DBorder(it, top, "#808080");
    Tk_3DBorderGC(top, bd, TK_3D_DARK_GC);
    XColor bg, dark, light;
    Tk_Get3DBorderColors(bd, &bg, &dark, &light);
    printf("border colors: %04x %04x %04x\n", bg.red, dark.red, light.red);

    Tcl_Eval(it, "update");
    Pixmap pm = Tk_GetPixmap(d, Tk_WindowId(top), 40, 20, Tk_Depth(top));
    GC gc = Tk_GetGC(top, 0, NULL);
    Tk_DrawCharsInContext(d, pm, gc, f, "hello world", 11, 6, 5, 0, 15);
    Tk_UnderlineCharsInContext(d, pm, gc, f, "hello world", 11, 0, 15, 6, 11);
    Tk_DrawHighlightBorder(top, gc, gc, 2, pm);
    Tk_FreePixmap(d, pm);
    Tk_FreeGC(d, gc);
    Tk_Free3DBorder(bd);
    Tk_FreeFont(f);
    printf("drawn\n");

    Tk_CreatePhotoImageFormatVersion3(&dotFormat);
    Tcl_Eval(it, "image create photo p -data dot; list [p get 0 0] [p cget -metadata]");
    printf("format version 3: %s\n", Tcl_GetStringResult(it));

    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
window obj: .
double pixels: 2.5
bad distance: 1 expected screen distance but got "big"
button 1 mask: 0x100, button 3 mask: 0x400
always show selection: 1
system default: NULL
other window of a container alone: NULL
<<Hello>> data: hi
menubars set
font description: a family and the size 12
measure in context: 5 bytes, width of world: 1
border colors: 8080 4d4d c0c0
drawn
format version 3: {255 0 0} {comment {one dot}}
```

## `Tk_NewWindowObj`

**Not in libztk yet.**

```c
Tcl_Obj *Tk_NewWindowObj(Tk_Window tkwin);
```

Gives a new value with the path name of TKWIN, with the window cached in it, so that `Tk_GetWindowFromObj` finds the window without a lookup.

**Memory.** The value has a reference count of 0. The caller owns it.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_GetDoublePixelsFromObj`

**Not in libztk yet.**

```c
int Tk_GetDoublePixelsFromObj(Tcl_Interp *interp, Tk_Window tkwin,
        Tcl_Obj *objPtr, double *doublePtr);
```

Reads a screen distance, such as `2.5`, `1c`, or `3p`, from OBJPTR as a count of pixels on the screen of TKWIN, and keeps the fraction that `Tk_GetPixelsFromObj` rounds.

**Memory.** It can change the internal form of OBJPTR.

**Errors.** `TCL_ERROR`, with `expected screen distance but got "big"` in the result of INTERP when INTERP is not NULL.

**Versions.** Tk 9.0 and 9.1.

## `Tk_GetButtonMask`

**Not in libztk yet.**

```c
unsigned Tk_GetButtonMask(unsigned button);
```

Gives the bit of the state of an event for the mouse button BUTTON: `0x100` for 1, `0x200` for 2, `0x400` for 3, `0x800` for 8, and `0x1000` for 9. The buttons 4 to 7 are the turns of a wheel, and they have no bit.

**Memory.** None.

**Errors.** 0 for 0, for 4 to 7, and for a button after 9.

**Versions.** Tk 9.0 and 9.1.

## `Tk_AlwaysShowSelection`

**Not in libztk yet.**

```c
int Tk_AlwaysShowSelection(Tk_Window tkwin);
```

Gives 1 when the widgets of the display of TKWIN show the selection even when they do not have the focus. The variable `::tk::AlwaysShowSelection` sets it: 1 by default on X11, and 0 after `set ::tk::AlwaysShowSelection 0`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_GetSystemDefault`

**Not in libztk yet.**

```c
Tcl_Obj *Tk_GetSystemDefault(Tk_Window tkwin, const char *dbName,
        const char *className);
```

Gives the default of the platform for the option DBNAME of class CLASSNAME of the widget TKWIN, or NULL when the platform has none. X11 has none, so it gives NULL there.

**Memory.** The platform owns the value. Do not free it.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_MakeContainer`

**Not in libztk yet.**

```c
void Tk_MakeContainer(Tk_Window tkwin);
```

Makes TKWIN a container: a window that the toplevel of another application, or of this one, can use with `-use`. The option `-container 1` of a frame calls it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_UseWindow`

**Not in libztk yet.**

```c
int Tk_UseWindow(Tcl_Interp *interp, Tk_Window tkwin, const char *string);
```

Makes the toplevel TKWIN an embedded window inside the container whose X window id is STRING. Call it before the X window of TKWIN exists. The option `-use` of a toplevel calls it.

**Memory.** None.

**Errors.** `TCL_ERROR`, with a message in the result of INTERP, such as `couldn't create child of window "0x1234"` for an id with no window.

**Versions.** Tk 9.0 and 9.1.

## `Tk_GetOtherWindow`

**Not in libztk yet.**

```c
Tk_Window Tk_GetOtherWindow(Tk_Window tkwin);
```

Gives the other half of an embedding in one application: the embedded toplevel of the container TKWIN, or the container of the embedded toplevel TKWIN. It gives NULL when there is no other half, as for a container with no window in it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_SendVirtualEvent`

**Not in libztk yet.**

```c
void Tk_SendVirtualEvent(Tk_Window tkwin, const char *eventName,
        Tcl_Obj *detail);
```

Queues the virtual event `<<EVENTNAME>>` for TKWIN, with DETAIL as the `%d` of a binding. The bindings run when the event loop takes the event, as at `update`.

**Memory.** The event holds a reference to DETAIL. DETAIL can be NULL.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_SetWindowMenubar`

**Not in libztk yet.**

```c
void Tk_SetWindowMenubar(Tcl_Interp *interp, Tk_Window tkwin,
        const char *oldMenuName, const char *menuName);
```

Makes the menu MENUNAME the menubar of the toplevel TKWIN in place of OLDMENUNAME, which can be NULL. The option `-menu` of a toplevel calls it.

**Memory.** None. Tk copies the names.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_SetMainMenubar`

**Not in libztk yet.**

```c
void Tk_SetMainMenubar(Tcl_Interp *interp, Tk_Window tkwin,
        const char *menuName);
```

Makes MENUNAME the menubar of the application, the menubar of macOS at the top of the screen. The example calls it on X11 with no error.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_FontGetDescription`

**Not in libztk yet.**

```c
Tcl_Obj *Tk_FontGetDescription(Tk_Font tkfont);
```

Gives the actual font of TKFONT as a list: the family, the size, and the styles that are not normal, such as `bold`. The family is the font that the system chose, so it can differ from the name that `Tk_GetFont` had.

**Memory.** A new value. The caller owns it.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_MeasureCharsInContext`

**Not in libztk yet.**

```c
int Tk_MeasureCharsInContext(Tk_Font tkfont, const char *string,
        Tcl_Size numBytes, Tcl_Size rangeStart, Tcl_Size rangeLength,
        int maxPixels, int flags, int *lengthPtr);
```

Measures the bytes from RANGESTART, RANGELENGTH long, of STRING, as `Tk_MeasureChars` does, with the rest of STRING as the context of the shapes of the letters. A NUMBYTES of -1 measures to the end of STRING. The flags are those of `Tk_MeasureChars`. It gives the count of bytes that fit in MAXPIXELS, and their width in `*LENGTHPTR`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_DrawCharsInContext`

**Not in libztk yet.**

```c
void Tk_DrawCharsInContext(Display *display, Drawable drawable, GC gc,
        Tk_Font tkfont, const char *string, Tcl_Size numBytes,
        Tcl_Size rangeStart, Tcl_Size rangeLength, int x, int y);
```

Draws the range of STRING as `Tk_DrawChars` does, with the rest of STRING as context. X and Y are the place of the start of all of STRING, not of the range.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_UnderlineCharsInContext`

**Not in libztk yet.**

```c
void Tk_UnderlineCharsInContext(Display *display, Drawable drawable, GC gc,
        Tk_Font tkfont, const char *string, Tcl_Size numBytes, int x, int y,
        Tcl_Size firstByte, Tcl_Size lastByte);
```

Underlines the bytes from FIRSTBYTE to LASTBYTE of STRING, which starts at X and Y, as `Tk_UnderlineChars` does, with the rest of STRING as context.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_ClipDrawableToRect`

**Not in libztk yet.**

```c
void Tk_ClipDrawableToRect(Display *display, Drawable d, int x, int y,
        int width, int height);
```

Clips the drawing on D to a rectangle. A WIDTH and a HEIGHT of -1 take the clip away. Only Tk on macOS has it: the library of Tk on X11 does not export it, and a program that calls it does not link. Through the stubs, slot 284 of the table of Tk 9.1 on X11 is NULL. For this reason the example does not call it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1, on macOS.

## `Tk_Get3DBorderColors`

**Not in libztk yet.**

```c
void Tk_Get3DBorderColors(Tk_3DBorder border, XColor *bgColorPtr,
        XColor *darkColorPtr, XColor *lightColorPtr);
```

Copies the background, the dark, and the light colors of BORDER. Tk makes the dark and the light colors at the first `Tk_3DBorderGC` or draw of the border; before that they are the background. For `#808080`, the dark red is `4d4d` and the light red is `c0c0`.

**Memory.** It copies the colors into the structures of the caller.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_DrawHighlightBorder`

**Not in libztk yet.**

```c
void Tk_DrawHighlightBorder(Tk_Window tkwin, GC fgGC, GC bgGC,
        int highlightWidth, Drawable drawable);
```

Draws the focus ring of a widget: a frame HIGHLIGHTWIDTH pixels wide on the edge of the size of TKWIN in DRAWABLE, with FGGC. BGGC is the GC of the background of the widget.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.

## `Tk_CreatePhotoImageFormatVersion3`

**Not in libztk yet.**

```c
void Tk_CreatePhotoImageFormatVersion3(
        const Tk_PhotoImageFormatVersion3 *formatPtr);
```

Adds a photo format, as `Tk_CreatePhotoImageFormat` does, whose procs take the metadata dict of the image: METADATAIN, the `-metadata` of the command, and METADATAOUT, a dict that the match and the read procs fill. The keys of METADATAOUT go into the `-metadata` of the photo.

**Memory.** Tk keeps the pointer FORMATPTR, so the structure must live to the end of the program.

**Errors.** None.

**Versions.** Tk 9.0 and 9.1.
