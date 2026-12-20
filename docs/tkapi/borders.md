# The Tk C API: 3D borders and drawing

The functions of a 3D border, a color with its light and dark shades, and the functions that draw a relief with it in a window or a pixmap, as each widget of Tk draws its border. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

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
    Tcl_Eval(it, "wm geometry . 120x80; update");
    Tk_3DBorder b = Tk_Get3DBorder(it, top, "#808080");
    printf("name: %s\n", Tk_NameOf3DBorder(b));
    XColor *c = Tk_3DBorderColor(b);
    printf("color: %04x %04x %04x\n", c->red, c->green, c->blue);
    printf("gcs: %d %d %d\n", Tk_3DBorderGC(top, b, TK_3D_FLAT_GC) != None,
        Tk_3DBorderGC(top, b, TK_3D_LIGHT_GC) != None, Tk_3DBorderGC(top, b, TK_3D_DARK_GC) != None);
    Tcl_Obj *o = Tcl_NewStringObj("#808080", -1);
    Tcl_IncrRefCount(o);
    Tk_3DBorder b2 = Tk_Alloc3DBorderFromObj(it, top, o);
    printf("same border: %d\n", b2 == b && Tk_Get3DBorderFromObj(top, o) == b);
    Tk_SetBackgroundFromBorder(top, b);
    printf("background: %d\n", Tk_Attributes(top)->background_pixel == c->pixel);
    Drawable d = Tk_WindowId(top);
    Tk_Fill3DRectangle(top, d, b, 0, 0, 120, 80, 2, TK_RELIEF_RAISED);
    Tk_Draw3DRectangle(top, d, b, 10, 10, 40, 30, 3, TK_RELIEF_SUNKEN);
    XPoint pts[3] = {{60, 70}, {90, 20}, {115, 70}};
    Tk_Fill3DPolygon(top, d, b, pts, 3, 2, TK_RELIEF_RIDGE);
    Tk_Draw3DPolygon(top, d, b, pts, 3, 1, TK_RELIEF_GROOVE);
    Tk_3DHorizontalBevel(top, d, b, 10, 50, 40, 4, 1, 1, 1, TK_RELIEF_RAISED);
    Tk_3DVerticalBevel(top, d, b, 55, 10, 4, 40, 1, TK_RELIEF_RAISED);
    XColor *red = Tk_GetColor(it, top, "red");
    Tk_DrawFocusHighlight(top, Tk_GCForColor(red, d), 2, d);
    Tk_FreeColor(red);
    printf("drawn\n");
    Tk_Free3DBorderFromObj(top, o);
    Tcl_DecrRefCount(o);
    Tk_Free3DBorder(b);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
name: #808080
color: 8080 8080 8080
gcs: 1 1 1
same border: 1
background: 1
drawn
```

## `Tk_Get3DBorder`

**Not in libztk yet.**

```c
Tk_3DBorder Tk_Get3DBorder(Tcl_Interp *interp, Tk_Window tkwin, const char *colorName);
```

Gives a 3D border of the color COLORNAME for the screen and the colormap of TKWIN: the flat color, a light color, a dark color, and a GC of each. Tk shares one border between the calls with the same color and screen.

**Memory.** Each call holds a reference. Free it with `Tk_Free3DBorder`.

**Errors.** NULL with a message in INTERP when COLORNAME is not a color.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Alloc3DBorderFromObj`

**Not in libztk yet.**

```c
Tk_3DBorder Tk_Alloc3DBorderFromObj(Tcl_Interp *interp, Tk_Window tkwin,
        Tcl_Obj *objPtr);
```

Does `Tk_Get3DBorder` with the color of OBJPTR, and keeps the border in the internal form of OBJPTR, so the next call with the same value finds it at once.

**Memory.** Each call holds a reference. Free it with `Tk_Free3DBorderFromObj`.

**Errors.** NULL with a message in INTERP when the value is not a color.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Get3DBorderFromObj`

**Not in libztk yet.**

```c
Tk_3DBorder Tk_Get3DBorderFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Gives the border that an earlier `Tk_Alloc3DBorderFromObj` made for OBJPTR on the screen of TKWIN, with no new reference.

**Memory.** It adds no reference.

**Errors.** None. A value with no border of the screen is a fault of the caller: Tk panics.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_NameOf3DBorder`

**Not in libztk yet.**

```c
const char *Tk_NameOf3DBorder(Tk_3DBorder border);
```

Gives the color name that made BORDER.

**Memory.** Tk owns the string while the border lives.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_3DBorderColor`

**Not in libztk yet.**

```c
XColor *Tk_3DBorderColor(Tk_3DBorder border);
```

Gives the flat color of BORDER, with its pixel.

**Memory.** Tk owns the color while the border lives.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_3DBorderGC`

**Not in libztk yet.**

```c
GC Tk_3DBorderGC(Tk_Window tkwin, Tk_3DBorder border, int which);
```

Gives a GC of BORDER: `TK_3D_FLAT_GC`, `TK_3D_LIGHT_GC`, or `TK_3D_DARK_GC`. Tk makes the light and dark GCs at the first use.

**Memory.** Tk owns the GC while the border lives. Do not change it.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Free3DBorder`

**Not in libztk yet.**

```c
void Tk_Free3DBorder(Tk_3DBorder border);
```

Drops a reference of `Tk_Get3DBorder`. Tk frees the colors and the GCs at the last reference.

**Memory.** One call for each `Tk_Get3DBorder`.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Free3DBorderFromObj`

**Not in libztk yet.**

```c
void Tk_Free3DBorderFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Drops a reference of `Tk_Alloc3DBorderFromObj` for OBJPTR on the screen of TKWIN.

**Memory.** One call for each `Tk_Alloc3DBorderFromObj`.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetBackgroundFromBorder`

**Not in libztk yet.**

```c
void Tk_SetBackgroundFromBorder(Tk_Window tkwin, Tk_3DBorder border);
```

Sets the background of the X window of TKWIN to the flat color of BORDER, so that the server clears it with that color.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Fill3DRectangle`

**Not in libztk yet.**

```c
void Tk_Fill3DRectangle(Tk_Window tkwin, Drawable drawable, Tk_3DBorder border,
        int x, int y, int width, int height, int borderWidth, int relief);
```

Fills the rectangle with the flat color and draws a border of BORDERWIDTH with RELIEF inside it, as a frame draws itself. TKWIN gives the display, the screen, and the colormap; DRAWABLE is a window or a pixmap of that screen.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Draw3DRectangle`

**Not in libztk yet.**

```c
void Tk_Draw3DRectangle(Tk_Window tkwin, Drawable drawable, Tk_3DBorder border,
        int x, int y, int width, int height, int borderWidth, int relief);
```

Draws only the border of the rectangle, inside its edges, and leaves the inside as it is. TKWIN gives the display, the screen, and the colormap; DRAWABLE is a window or a pixmap of that screen.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Fill3DPolygon`

**Not in libztk yet.**

```c
void Tk_Fill3DPolygon(Tk_Window tkwin, Drawable drawable, Tk_3DBorder border,
        XPoint *pointPtr, int numPoints, int borderWidth, int leftRelief);
```

Fills the polygon of the points with the flat color and draws a border of BORDERWIDTH on the left of each edge, seen from each point to the next, with LEFTRELIEF.

**Memory.** The caller owns the points.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Draw3DPolygon`

**Not in libztk yet.**

```c
void Tk_Draw3DPolygon(Tk_Window tkwin, Drawable drawable, Tk_3DBorder border,
        XPoint *pointPtr, int numPoints, int borderWidth, int leftRelief);
```

Draws only the border of the polygon, as `Tk_Fill3DPolygon` does.

**Memory.** The caller owns the points.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_3DHorizontalBevel`

**Not in libztk yet.**

```c
void Tk_3DHorizontalBevel(Tk_Window tkwin, Drawable drawable, Tk_3DBorder border,
        int x, int y, int width, int height, int leftIn, int rightIn,
        int topBevel, int relief);
```

Draws a horizontal bevel, the top or the bottom edge of a border, in the rectangle. LEFTIN and RIGHTIN say whether each end slants in or out, and TOPBEVEL says whether it is a top edge. The text widget uses it for the relief of a range of text.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_3DVerticalBevel`

**Not in libztk yet.**

```c
void Tk_3DVerticalBevel(Tk_Window tkwin, Drawable drawable, Tk_3DBorder border,
        int x, int y, int width, int height, int leftBevel, int relief);
```

Draws a vertical bevel, the left edge when LEFTBEVEL is not 0, else the right edge, in the rectangle.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DrawFocusHighlight`

**Not in libztk yet.**

```c
void Tk_DrawFocusHighlight(Tk_Window tkwin, GC gc, int width, Drawable drawable);
```

Draws the ring of the focus highlight of WIDTH around the edge of TKWIN with GC, as a widget with `-highlightthickness` does.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
