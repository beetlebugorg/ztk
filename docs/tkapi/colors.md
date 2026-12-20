# The Tk C API: colors, GCs, and pixmaps

The functions of the colors of a value, the graphics contexts that Tk shares, and the pixmaps that a widget draws into off screen. [Values of options](values.md) has `Tk_GetColor`. libztk does not have these yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Tk_MakeWindowExist(top);
    Tcl_Obj *o = Tcl_NewStringObj("SteelBlue", -1);
    Tcl_IncrRefCount(o);
    XColor *c = Tk_AllocColorFromObj(it, top, o);
    printf("name: %s\n", Tk_NameOfColor(c));
    printf("rgb: %04x %04x %04x\n", c->red, c->green, c->blue);
    printf("same: %d\n", Tk_GetColorFromObj(top, o) == c);
    XColor want = {0, 0x1000, 0x2000, 0x3000, 0, 0};
    XColor *v = Tk_GetColorByValue(top, &want);
    printf("by value: %s\n", Tk_NameOfColor(v));
    XGCValues gv;
    gv.foreground = c->pixel;
    gv.line_width = 2;
    GC gc = Tk_GetGC(top, GCForeground | GCLineWidth, &gv);
    GC gc2 = Tk_GetGC(top, GCForeground | GCLineWidth, &gv);
    printf("shared gc: %d\n", gc == gc2);
    printf("gc for color: %d\n", Tk_GCForColor(c, Tk_WindowId(top)) != None);
    Pixmap p = Tk_GetPixmap(Tk_Display(top), Tk_WindowId(top), 30, 20, Tk_Depth(top));
    printf("pixmap: %d\n", p != None);
    Tk_FreePixmap(Tk_Display(top), p);
    Tk_FreeGC(Tk_Display(top), gc2);
    Tk_FreeGC(Tk_Display(top), gc);
    Tk_FreeColor(v);
    Tk_FreeColorFromObj(top, o);
    Tcl_DecrRefCount(o);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
name: SteelBlue
rgb: 4646 8282 b4b4
same: 1
by value: #102030
shared gc: 1
gc for color: 1
pixmap: 1
```

## `Tk_AllocColorFromObj`

**Not in libztk yet.**

```c
XColor *Tk_AllocColorFromObj(Tcl_Interp *interp, Tk_Window tkwin, Tcl_Obj *objPtr);
```

Does `Tk_GetColor` with the value of OBJPTR, and keeps the color in the internal form of OBJPTR, so the next call with the same value finds it at once. The forms of a value are those of `Tk_GetColor`: a name, or `#` with 3, 6, 9, or 12 hex digits.

**Memory.** Each call holds a reference. Free it with `Tk_FreeColorFromObj`.

**Errors.** NULL with a message in INTERP when the value is not a color.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetColorFromObj`

**Not in libztk yet.**

```c
XColor *Tk_GetColorFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Gives the color that an earlier `Tk_AllocColorFromObj` made for OBJPTR on the screen of TKWIN, with no new reference, or NULL when there is none.

**Memory.** It adds no reference.

**Errors.** NULL when no color of the value exists on the screen.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetColorByValue`

**Not in libztk yet.**

```c
XColor *Tk_GetColorByValue(Tk_Window tkwin, XColor *colorPtr);
```

Gives a color with the red, the green, and the blue of COLORPTR on the screen of TKWIN. Its name is the form `#rrggbb`.

**Memory.** Each call holds a reference. Free it with `Tk_FreeColor`. The caller keeps COLORPTR.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_NameOfColor`

**Not in libztk yet.**

```c
const char *Tk_NameOfColor(XColor *colorPtr);
```

Gives the name that made a color of Tk, or the form `#rrggbb` for a color of `Tk_GetColorByValue` or of another source.

**Memory.** Tk owns the string. Copy it before the next call: the `#` form uses one buffer.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeColor`

**Not in libztk yet.**

```c
void Tk_FreeColor(XColor *colorPtr);
```

Drops a reference of `Tk_GetColor` or `Tk_GetColorByValue`. Tk frees the color at the last reference.

**Memory.** One call for each get.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeColorFromObj`

**Not in libztk yet.**

```c
void Tk_FreeColorFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Drops a reference of `Tk_AllocColorFromObj` for OBJPTR on the screen of TKWIN.

**Memory.** One call for each alloc.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GCForColor`

**Not in libztk yet.**

```c
GC Tk_GCForColor(XColor *colorPtr, Drawable drawable);
```

Gives a GC whose foreground is the color, for a drawable of the screen of the color. The text and the canvas use it to draw in one color.

**Memory.** Tk owns the GC while the color lives. Do not change it or free it.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetGC`

**Not in libztk yet.**

```c
GC Tk_GetGC(Tk_Window tkwin, unsigned long valueMask, XGCValues *valuePtr);
```

Gives a GC with the fields of VALUEPTR that VALUEMASK names, for the screen and the depth of TKWIN. Tk shares one GC between the calls with the same values, so the caller must not change it.

**Memory.** Each call holds a reference. Free it with `Tk_FreeGC`. The caller keeps VALUEPTR.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeGC`

**Not in libztk yet.**

```c
void Tk_FreeGC(Display *display, GC gc);
```

Drops a reference of `Tk_GetGC`. Tk frees the GC at the last reference.

**Memory.** One call for each `Tk_GetGC`.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetPixmap`

**Not in libztk yet.**

```c
Pixmap Tk_GetPixmap(Display *display, Drawable d, int width, int height, int depth);
```

Makes a pixmap of WIDTH, HEIGHT, and DEPTH on the screen of the drawable D. A widget draws into one off screen and copies it to its window, so that a redraw does not flicker.

**Memory.** The caller frees it with `Tk_FreePixmap`.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreePixmap`

**Not in libztk yet.**

```c
void Tk_FreePixmap(Display *display, Pixmap pixmap);
```

Frees a pixmap of `Tk_GetPixmap`.

**Memory.** Do not use the pixmap after the call.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
