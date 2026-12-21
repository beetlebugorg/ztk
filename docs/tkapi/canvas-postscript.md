# The Tk C API: canvas PostScript

The functions that write the PostScript of a canvas item for `postscript`: a path, a font, a stipple, and a bitmap, and a new value of `-smooth` with its PostScript. [Canvas item types](canvas-items.md) has the item types, `Tk_CanvasPsY`, `Tk_CanvasPsColor`, and `Tk_CanvasPsOutline`. libztk does not have these yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <string.h>
#include <tk.h>

/* A smooth method "steps": a line through the points in stairs. */
static int stepsCoords(Tk_Canvas c, double *pts, int n, int numSteps, XPoint xPoints[],
        double dblPoints[]) {
    int out = 2 * n - 1;
    if (xPoints == NULL && dblPoints == NULL) return out;
    for (int i = 0, k = 0; i < n; i++) {
        double xy[4] = {pts[2 * i], pts[2 * i + 1], 0, 0};
        int m = 1;
        if (i + 1 < n) {
            xy[2] = pts[2 * i + 2];
            xy[3] = pts[2 * i + 1];
            m = 2;
        }
        for (int j = 0; j < m; j++, k++) {
            if (xPoints != NULL) {
                Tk_CanvasDrawableCoords(c, xy[2 * j], xy[2 * j + 1], &xPoints[k].x, &xPoints[k].y);
            } else {
                dblPoints[2 * k] = xy[2 * j];
                dblPoints[2 * k + 1] = xy[2 * j + 1];
            }
        }
    }
    return out;
}

static void stepsPs(Tcl_Interp *it, Tk_Canvas c, double *pts, int n, int numSteps) {
    double d[64];
    int k = stepsCoords(c, pts, n, numSteps, NULL, d);
    Tk_CanvasPsPath(it, c, d, k);
}

static const Tk_SmoothMethod steps = {"steps", stepsCoords, stepsPs};

/* A "mark" item: a label in a font, over a stipple, with a bitmap. */
typedef struct {
    Tk_Item header;
    double x, y;
    Tk_Font font;
    Pixmap bitmap;
} Mark;

static int markCreate(Tcl_Interp *it, Tk_Canvas c, Tk_Item *item, int objc, Tcl_Obj *const objv[]) {
    Mark *m = (Mark *)item;
    Tk_Window win = Tk_CanvasTkwin(c);
    Tk_CanvasGetCoordFromObj(it, c, objv[0], &m->x);
    Tk_CanvasGetCoordFromObj(it, c, objv[1], &m->y);
    m->font = Tk_GetFont(it, win, "Helvetica 12");
    m->bitmap = Tk_GetBitmap(it, win, "gray50");
    item->x1 = (int)m->x;
    item->y1 = (int)m->y;
    item->x2 = (int)m->x + 16;
    item->y2 = (int)m->y + 16;
    return TCL_OK;
}

static void markDelete(Tk_Canvas c, Tk_Item *item, Display *dpy) {
    Mark *m = (Mark *)item;
    Tk_FreeFont(m->font);
    Tk_FreeBitmap(dpy, m->bitmap);
}

static int markPs(Tcl_Interp *it, Tk_Canvas c, Tk_Item *item, int prepass) {
    Mark *m = (Mark *)item;
    if (Tk_CanvasPsFont(it, c, m->font) != TCL_OK) return TCL_ERROR;
    double box[8] = {m->x, m->y, m->x + 16, m->y, m->x + 16, m->y + 16, m->x, m->y + 16};
    Tk_CanvasPsPath(it, c, box, 4);
    if (Tk_CanvasPsStipple(it, c, m->bitmap) != TCL_OK) return TCL_ERROR;
    char buf[100];
    snprintf(buf, sizeof buf, "%.15g %.15g translate\n", m->x, Tk_CanvasPsY(c, m->y + 16));
    Tcl_AppendResult(it, "gsave\n", buf, "16 16 scale\n", NULL);
    if (Tk_CanvasPsBitmap(it, c, m->bitmap, 0, 0, 16, 16) != TCL_OK) return TCL_ERROR;
    Tcl_AppendResult(it, "grestore\n", NULL);
    return TCL_OK;
}

static int markConfigure(Tcl_Interp *it, Tk_Canvas c, Tk_Item *item, int objc,
        Tcl_Obj *const objv[], int flags) {
    return TCL_OK;
}

static void markDisplay(Tk_Canvas c, Tk_Item *item, Display *dpy, Drawable dr, int x, int y,
        int w, int h) {
}

static double markPoint(Tk_Canvas c, Tk_Item *item, double *p) {
    return 1.0;
}

static int markArea(Tk_Canvas c, Tk_Item *item, double *r) {
    return -1;
}

static Tk_ConfigSpec noSpecs[] = {{TK_CONFIG_END, NULL, NULL, NULL, NULL, 0, 0, NULL}};

static Tk_ItemType markType = {
    "mark", sizeof(Mark), markCreate, noSpecs, markConfigure, NULL, markDelete, markDisplay,
    TK_CONFIG_OBJS, markPoint, markArea, markPs, NULL, NULL,
    NULL, NULL, NULL, NULL, NULL, NULL, NULL, 0, NULL, NULL};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_CreateSmoothMethod(it, &steps);
    Tk_CreateItemType(&markType);
    Tcl_Eval(it, "canvas .c -width 120 -height 80; pack .c; update");
    int r = Tcl_Eval(it, ".c create line 10 10 50 40 90 20 -smooth steps; .c coords 1");
    printf("line: %d %s\n", r, Tcl_GetStringResult(it));
    printf("smooth: %s\n", (Tcl_Eval(it, ".c itemcget 1 -smooth"), Tcl_GetStringResult(it)));
    Tcl_Eval(it, ".c create mark 60 40; update");
    r = Tcl_Eval(it, ".c postscript");
    const char *ps = Tcl_GetStringResult(it);
    printf("postscript: %d\n", r);
    printf("path: %d\n", strstr(ps, "lineto") != NULL);
    printf("font: %d\n", strstr(ps, "findfont") != NULL);
    printf("stipple: %d\n", strstr(ps, "StippleFill") != NULL);
    printf("bitmap: %d\n", strstr(ps, "imagemask") != NULL);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
line: 0 10.0 10.0 50.0 40.0 90.0 20.0
smooth: steps
postscript: 0
path: 1
font: 1
stipple: 1
bitmap: 1
```

## `Tk_CreateSmoothMethod`

**Not in libztk yet.**

```c
void Tk_CreateSmoothMethod(Tcl_Interp *interp, const Tk_SmoothMethod *method);
```

Adds a value of the option `-smooth` of the line and the polygon items, in the interp. `coordProc` gives the points of the smoothed path: with both arrays NULL it gives their count, else it fills XPOINTS in the coordinates of the drawable or DBLPOINTS in canvas coordinates. `postscriptProc` appends the path of PostScript.

**Memory.** Tk keeps the pointer: METHOD must live as long as the interp.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CanvasPsPath`

**Not in libztk yet.**

```c
void Tk_CanvasPsPath(Tcl_Interp *interp, Tk_Canvas canvas, double *coordPtr,
        int numPoints);
```

Appends to the result of INTERP a path of PostScript through the NUMPOINTS points of COORDPTR, as a `moveto` and a `lineto` for each next point, with Y converted for the page.

**Memory.** The caller owns the points.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CanvasPsFont`

**Not in libztk yet.**

```c
int Tk_CanvasPsFont(Tcl_Interp *interp, Tk_Canvas canvas, Tk_Font tkfont);
```

Appends to the result of INTERP the PostScript that selects TKFONT, with `findfont`, `scalefont`, and `setfont`. The name of the PostScript font comes from the option `-fontmap` of `postscript`, else from the family and the style of TKFONT. The prepass of `postscript` records the font for the header of the page.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when the entry of `-fontmap` is bad.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CanvasPsStipple`

**Not in libztk yet.**

```c
int Tk_CanvasPsStipple(Tcl_Interp *interp, Tk_Canvas canvas, Pixmap bitmap);
```

Appends to the result of INTERP the PostScript that fills the current path with the stipple BITMAP in the current color, with the procedure `StippleFill` of the prolog.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when Tk cannot read the bitmap.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CanvasPsBitmap`

**Not in libztk yet.**

```c
int Tk_CanvasPsBitmap(Tcl_Interp *interp, Tk_Canvas canvas, Pixmap bitmap,
        int x, int y, int width, int height);
```

Appends to the result of INTERP the PostScript of the part of BITMAP at X and Y, WIDTH by HEIGHT, as the data of an `imagemask` in hex. The caller sets the scale and the place of the image first, as the example does.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when Tk cannot read the bitmap.

**Versions.** Tk 8.6, 9.0, and 9.1.
