# The Tk C API: canvas item types

The functions that a new type of canvas item uses: the type, the coordinates of the canvas, the redraw, the tags, and the outline, and the PostScript of the outline. The example makes a type `dot`, a square around a point in the color of its outline. [Canvas PostScript](canvas-postscript.md) has the other PostScript functions. libztk does not have these yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <tk.h>

/* A "dot" item: a square of a radius around one point, filled with the
   color of its outline. */
typedef struct {
    Tk_Item header;
    double x, y, r;
    Tk_Outline outline;
    Tk_3DBorder fill;
} Dot;

static int displayed = 0;
static Tk_Canvas canvas;

static Tk_CustomOption tagsOption = {Tk_CanvasTagsParseProc, Tk_CanvasTagsPrintProc, NULL};

static Tk_ConfigSpec specs[] = {
    {TK_CONFIG_DOUBLE, "-radius", NULL, NULL, "5", Tk_Offset(Dot, r), 0, NULL},
    {TK_CONFIG_COLOR, "-outline", NULL, NULL, "black", Tk_Offset(Dot, outline.color), 0, NULL},
    {TK_CONFIG_DOUBLE, "-width", NULL, NULL, "1", Tk_Offset(Dot, outline.width), 0, NULL},
    {TK_CONFIG_CUSTOM, "-tags", NULL, NULL, NULL, 0, TK_CONFIG_NULL_OK, &tagsOption},
    {TK_CONFIG_END, NULL, NULL, NULL, NULL, 0, 0, NULL}};

static void bbox(Tk_Canvas c, Dot *d) {
    double w = d->r + d->outline.width;
    d->header.x1 = (int)(d->x - w);
    d->header.y1 = (int)(d->y - w);
    d->header.x2 = (int)(d->x + w + 1);
    d->header.y2 = (int)(d->y + w + 1);
}

static int configure(Tcl_Interp *it, Tk_Canvas c, Tk_Item *item, int objc,
        Tcl_Obj *const objv[], int flags) {
    Dot *d = (Dot *)item;
    Tk_Window win = Tk_CanvasTkwin(c);
    if (Tk_ConfigureWidget(it, win, specs, objc, (const char **)objv, (char *)d,
            flags | TK_CONFIG_OBJS) != TCL_OK) return TCL_ERROR;
    XGCValues gv;
    unsigned long mask = Tk_ConfigOutlineGC(&gv, c, item, &d->outline);
    GC gc = mask ? Tk_GetGC(win, mask, &gv) : None;
    if (d->outline.gc != None) Tk_FreeGC(Tk_Display(win), d->outline.gc);
    d->outline.gc = gc;
    Tk_3DBorder fill = Tk_Get3DBorder(it, win, Tk_NameOfColor(d->outline.color));
    if (d->fill != NULL) Tk_Free3DBorder(d->fill);
    d->fill = fill;
    bbox(c, d);
    return TCL_OK;
}

static int coords(Tcl_Interp *it, Tk_Canvas c, Tk_Item *item, int objc, Tcl_Obj *const objv[]) {
    Dot *d = (Dot *)item;
    if (objc == 0) {
        Tcl_Obj *l = Tcl_NewObj();
        Tcl_ListObjAppendElement(it, l, Tcl_NewDoubleObj(d->x));
        Tcl_ListObjAppendElement(it, l, Tcl_NewDoubleObj(d->y));
        Tcl_SetObjResult(it, l);
        return TCL_OK;
    }
    if (objc != 2) {
        Tcl_SetResult(it, "a dot has 2 coordinates", TCL_STATIC);
        return TCL_ERROR;
    }
    if (Tk_CanvasGetCoordFromObj(it, c, objv[0], &d->x) != TCL_OK ||
            Tk_CanvasGetCoordFromObj(it, c, objv[1], &d->y) != TCL_OK) return TCL_ERROR;
    bbox(c, d);
    return TCL_OK;
}

static int create(Tcl_Interp *it, Tk_Canvas c, Tk_Item *item, int objc, Tcl_Obj *const objv[]) {
    Dot *d = (Dot *)item;
    canvas = c;
    Tk_CreateOutline(&d->outline);
    d->r = 5;
    d->fill = NULL;
    if (objc < 2 || coords(it, c, item, 2, objv) != TCL_OK) return TCL_ERROR;
    return configure(it, c, item, objc - 2, objv + 2, 0);
}

static void delete(Tk_Canvas c, Tk_Item *item, Display *dpy) {
    Dot *d = (Dot *)item;
    Tk_FreeOptions(specs, (char *)d, dpy, 0);
    Tk_DeleteOutline(dpy, &d->outline);
    if (d->fill != NULL) Tk_Free3DBorder(d->fill);
}



static void display(Tk_Canvas c, Tk_Item *item, Display *dpy, Drawable dr, int x, int y,
        int w, int h) {
    Dot *d = (Dot *)item;
    short x1, y1, x2, y2;
    Tk_CanvasDrawableCoords(c, d->x - d->r, d->y - d->r, &x1, &y1);
    Tk_CanvasDrawableCoords(c, d->x + d->r, d->y + d->r, &x2, &y2);
    if (d->outline.gc == None) return;
    Tk_ChangeOutlineGC(c, item, &d->outline);
    Tk_CanvasSetStippleOrigin(c, d->outline.gc);
    Tk_CanvasSetOffset(c, d->outline.gc, &d->outline.tsoffset);
    Tk_Fill3DRectangle(Tk_CanvasTkwin(c), dr, d->fill, x1, y1, x2 - x1, y2 - y1, 0, TK_RELIEF_FLAT);
    Tk_ResetOutlineGC(c, item, &d->outline);
    displayed++;
}

static double point(Tk_Canvas c, Tk_Item *item, double *p) {
    Dot *d = (Dot *)item;
    double dx = p[0] - d->x, dy = p[1] - d->y, dist = dx * dx + dy * dy;
    return dist <= d->r * d->r ? 0.0 : 1.0;
}

static int area(Tk_Canvas c, Tk_Item *item, double *r) {
    Dot *d = (Dot *)item;
    if (r[0] <= d->x - d->r && r[2] >= d->x + d->r && r[1] <= d->y - d->r && r[3] >= d->y + d->r)
        return 1;
    if (r[2] < d->x - d->r || r[0] > d->x + d->r || r[3] < d->y - d->r || r[1] > d->y + d->r)
        return -1;
    return 0;
}

static int postscript(Tcl_Interp *it, Tk_Canvas c, Tk_Item *item, int prepass) {
    Dot *d = (Dot *)item;
    char buf[200];
    double y = Tk_CanvasPsY(c, d->y);
    snprintf(buf, sizeof buf, "%.15g %.15g moveto %.15g 0 rlineto 0 %.15g rlineto %.15g 0 rlineto closepath\n",
        d->x - d->r, y - d->r, 2 * d->r, 2 * d->r, -2 * d->r);
    Tcl_AppendResult(it, buf, NULL);
    if (Tk_CanvasPsColor(it, c, d->outline.color) != TCL_OK) return TCL_ERROR;
    return Tk_CanvasPsOutline(c, item, &d->outline);
}

static void scale(Tk_Canvas c, Tk_Item *item, double ox, double oy, double sx, double sy) {
    Dot *d = (Dot *)item;
    d->x = ox + sx * (d->x - ox);
    d->y = oy + sy * (d->y - oy);
    bbox(c, d);
}

static void translate(Tk_Canvas c, Tk_Item *item, double dx, double dy) {
    Dot *d = (Dot *)item;
    d->x += dx;
    d->y += dy;
    bbox(c, d);
}

static Tk_ItemType dotType = {
    "dot", sizeof(Dot), create, specs, configure, coords, delete, display,
    TK_CONFIG_OBJS, point, area, postscript, scale, translate,
    NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0, NULL, NULL};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_CreateItemType(&dotType);
    int n = 0;
    for (Tk_ItemType *t = Tk_GetItemTypes(); t != NULL; t = t->nextPtr) n += strcmp(t->name, "dot") == 0;
    printf("type listed: %d\n", n);
    Tcl_Eval(it, "canvas .c -width 100 -height 80; pack .c; update");
    Tcl_Eval(it, ".c create dot 30 20 -radius 8 -tags {a b}; update");
    printf("coords: %s\n", (Tcl_Eval(it, ".c coords 1"), Tcl_GetStringResult(it)));
    printf("tags: %s\n", (Tcl_Eval(it, ".c itemcget 1 -tags"), Tcl_GetStringResult(it)));
    printf("type: %s\n", (Tcl_Eval(it, ".c type 1"), Tcl_GetStringResult(it)));
    printf("closest: %s\n", (Tcl_Eval(it, ".c find overlapping 25 15 35 25"), Tcl_GetStringResult(it)));
    Tcl_Eval(it, ".c move 1 10 5; .c coords 1 1c 1c");
    printf("1c: %d\n", (Tcl_Eval(it, "expr {[lindex [.c coords 1] 0] == [winfo fpixels .c 1c]}"),
        atoi(Tcl_GetStringResult(it))));
    double v;
    Tk_CanvasGetCoord(it, canvas, "2i", &v);
    printf("2i is 2 x 1i: %d\n", (Tcl_Eval(it, "winfo fpixels .c 1i"), v == 2 * atof(Tcl_GetStringResult(it))));
    Tcl_Eval(it, ".c xview moveto 0; .c configure -scrollregion {-50 -50 150 150}; .c xview moveto 0.25; update");
    short sx, sy;
    Tk_CanvasWindowCoords(canvas, 0, 0, &sx, &sy);
    printf("origin in window: %d %d\n", sx, sy);
    Tk_CanvasEventuallyRedraw(canvas, 0, 0, 100, 100);
    Tk_CanvasTextInfo *ti = Tk_CanvasGetTextInfo(canvas);
    printf("text info: %d\n", ti != NULL && ti->selItemPtr == NULL);
    printf("displayed: %d\n", displayed > 0);
    int r = Tcl_Eval(it, ".c postscript");
    printf("postscript: %d %d\n", r, strstr(Tcl_GetStringResult(it), "closepath") != NULL);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
type listed: 1
coords: 30.0 20.0
tags: a b
type: dot
closest: 1
1c: 1
2i is 2 x 1i: 1
origin in window: 1 0
text info: 1
displayed: 1
postscript: 0 1
```

## `Tk_CreateItemType`

**Not in libztk yet.**

```c
void Tk_CreateItemType(const Tk_ItemType *typePtr);
```

Adds the item type TYPEPTR to each canvas of the process, so that `.c create NAME` makes one. A type of the same name replaces the earlier one. The procs of the type do the work of an item: create, configure, coords, delete, display, point, area, postscript, scale, and translate, and for text the index, the cursor, the selection, the insert, and the delete of characters. `itemSize` is the size of the record of an item, which starts with a `Tk_Item`. Set `alwaysRedraw` to `TK_CONFIG_OBJS` for the procs that take `Tcl_Obj` arguments, as the example does.

**Memory.** Tk keeps the pointer: TYPEPTR must live as long as the process. A static struct is the usual form.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_GetItemTypes`

**Not in libztk yet.**

```c
Tk_ItemType *Tk_GetItemTypes(void);
```

Gives the first item type of the list, built-in and added. `nextPtr` links the next.

**Memory.** Tk owns the list.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasTkwin`

**Not in libztk yet.**

```c
Tk_Window Tk_CanvasTkwin(Tk_Canvas canvas);
```

Gives the window of a canvas, for a GC, a color, or a font of an item.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasGetCoord`

**Not in libztk yet.**

```c
int Tk_CanvasGetCoord(Tcl_Interp *interp, Tk_Canvas canvas, const char *string,
        double *doublePtr);
```

Reads a canvas distance in a form of `Tk_GetPixels`, such as `2i` or `1c`, and stores it in pixels as a double.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when STRING is not a distance.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasGetCoordFromObj`

**Not in libztk yet.**

```c
int Tk_CanvasGetCoordFromObj(Tcl_Interp *interp, Tk_Canvas canvas,
        Tcl_Obj *obj, double *doublePtr);
```

Does `Tk_CanvasGetCoord` with the value of OBJ. The coords proc of an item uses it for each coordinate.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP, as `Tk_CanvasGetCoord`.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasDrawableCoords`

**Not in libztk yet.**

```c
void Tk_CanvasDrawableCoords(Tk_Canvas canvas, double x, double y,
        short *drawableXPtr, short *drawableYPtr);
```

Converts a canvas point to the coordinates of the drawable that the display proc gets. The canvas draws into a pixmap of the area that changed, so these differ from the window coordinates.

**Memory.** None.

**Errors.** None. A point out of the range of a short is clipped.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasWindowCoords`

**Not in libztk yet.**

```c
void Tk_CanvasWindowCoords(Tk_Canvas canvas, double x, double y,
        short *screenXPtr, short *screenYPtr);
```

Converts a canvas point to the coordinates of the window of the canvas, with its scroll.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasEventuallyRedraw`

**Not in libztk yet.**

```c
void Tk_CanvasEventuallyRedraw(Tk_Canvas canvas, int x1, int y1, int x2, int y2);
```

Asks the canvas to draw the area again at idle time. An item calls it for its old box and its new box when it changes in a way that the canvas does not see.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasSetStippleOrigin`

**Not in libztk yet.**

```c
void Tk_CanvasSetStippleOrigin(Tk_Canvas canvas, GC gc);
```

Sets the stipple origin of GC so that a stipple stays in place when the canvas scrolls or draws a part. Call it in the display proc before a stippled draw.

**Memory.** None.

**Errors.** None. GC must be a real GC.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasSetOffset`

**Not in libztk yet.**

```c
void Tk_CanvasSetOffset(Tk_Canvas canvas, GC gc, Tk_TSOffset *offset);
```

Sets the stipple origin of GC from an offset of the option `-offset`, relative to the canvas or to the item.

**Memory.** None.

**Errors.** None. GC must be a real GC.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasGetTextInfo`

**Not in libztk yet.**

```c
Tk_CanvasTextInfo *Tk_CanvasGetTextInfo(Tk_Canvas canvas);
```

Gives the shared state of text in the canvas: the item with the selection, the first and the last character of the selection, the item with the focus, the insert cursor, and the colors of the selection.

**Memory.** Tk owns the struct. Read it; an item of text writes only the fields of its own selection.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasTagsParseProc`

**Not in libztk yet.**

```c
int Tk_CanvasTagsParseProc(ClientData clientData, Tcl_Interp *interp,
        Tk_Window tkwin, const char *value, char *widgRec, int offset);
```

The parse proc of the option `-tags` of an item, for a `Tk_CustomOption` in the config specs of the type. It sets the tags of the item from a list.

**Memory.** Tk owns the tags of the item.

**Errors.** `TCL_ERROR` with a message in INTERP when VALUE is not a list.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasTagsPrintProc`

**Not in libztk yet.**

```c
const char *Tk_CanvasTagsPrintProc(ClientData clientData, Tk_Window tkwin,
        char *widgRec, int offset, Tcl_FreeProc **freeProcPtr);
```

The print proc of the option `-tags`: it gives the tags of the item as a list, for `itemcget` and `itemconfigure`.

**Memory.** It sets FREEPROCPTR to the proc that frees the string.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CreateOutline`

**Not in libztk yet.**

```c
void Tk_CreateOutline(Tk_Outline *outline);
```

Sets each field of an outline to its default: no GC, the width 1, no dash, no color, and no stipple. The create proc of an item calls it before the first configure.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_ConfigOutlineGC`

**Not in libztk yet.**

```c
int Tk_ConfigOutlineGC(XGCValues *gcValues, Tk_Canvas canvas, Tk_Item *item,
        Tk_Outline *outline);
```

Fills GCVALUES from the outline for the state of the item: the color, the width, the dash, and the stipple. It gives the mask of the fields that it set, or 0 when the outline has no color, so that the item draws no outline.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_ChangeOutlineGC`

**Not in libztk yet.**

```c
int Tk_ChangeOutlineGC(Tk_Canvas canvas, Tk_Item *item, Tk_Outline *outline);
```

Changes the GC of the outline for the state of the item, such as an active dash or a stipple, before the display proc draws it. It gives 1 when it changed the GC.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_ResetOutlineGC`

**Not in libztk yet.**

```c
int Tk_ResetOutlineGC(Tk_Canvas canvas, Tk_Item *item, Tk_Outline *outline);
```

Puts back what `Tk_ChangeOutlineGC` changed in the GC, after the draw. It gives 1 when it changed the GC.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_DeleteOutline`

**Not in libztk yet.**

```c
void Tk_DeleteOutline(Display *display, Tk_Outline *outline);
```

Frees the GC, the colors, the stipples, and the dashes of an outline.

**Memory.** The delete proc of an item calls it once.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasPsY`

**Not in libztk yet.**

```c
double Tk_CanvasPsY(Tk_Canvas canvas, double y);
```

Converts a canvas Y to the Y of PostScript, which grows up, for the page of `postscript`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasPsColor`

**Not in libztk yet.**

```c
int Tk_CanvasPsColor(Tcl_Interp *interp, Tk_Canvas canvas, XColor *colorPtr);
```

Appends to the result of INTERP the PostScript that sets the color, as `setrgbcolor`, or the commands of the option `-colormap` of `postscript`. In the prepass of `postscript` it appends nothing.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when the color map of `-colormap` has a bad value.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.

## `Tk_CanvasPsOutline`

**Not in libztk yet.**

```c
int Tk_CanvasPsOutline(Tk_Canvas canvas, Tk_Item *item, Tk_Outline *outline);
```

Appends to the result of the interp of the canvas the PostScript that strokes the current path with the outline: the width, the dash, the color, and the stipple, for the state of the item.

**Memory.** None.

**Errors.** `TCL_ERROR` when the stipple cannot be written.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 passes `Tcl_Size` where Tk 8.6 passes `int` for a count of objects.
