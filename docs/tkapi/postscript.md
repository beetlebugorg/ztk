# The Tk C API: PostScript of images

The functions that the postscript proc of an image type uses to write the PostScript of `postscript` of a canvas: a path, a color, a stipple, a bitmap, a font, and pixels, and the PostScript of another image. They are the forms of the functions of [Canvas PostScript](canvas-postscript.md) that take a `Tk_PostscriptInfo` in place of a canvas. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <string.h>
#include <tk.h>

/* An image type "badge" that draws nothing on the screen and writes its
   PostScript with the Tk_Postscript functions: a box in a color, a
   stipple, a bitmap, a line of text, and a photo. */
static int badgeCreate(Tcl_Interp *it, const char *name, int objc, Tcl_Obj *const objv[],
        const Tk_ImageType *type, Tk_ImageMaster model, ClientData *cdPtr) {
    Tk_ImageChanged(model, 0, 0, 40, 20, 40, 20);
    *cdPtr = model;
    return TCL_OK;
}

static ClientData badgeGet(Tk_Window tkwin, ClientData model) {
    return model;
}

static void badgeDisplay(ClientData inst, Display *dpy, Drawable d, int ix, int iy, int w, int h,
        int dx, int dy) {
}

static void badgeFree(ClientData inst, Display *dpy) {
}

static void badgeDelete(ClientData model) {
}

static int badgePs(ClientData cd, Tcl_Interp *it, Tk_Window tkwin, Tk_PostscriptInfo ps,
        int x, int y, int w, int h, int prepass) {
    Tk_Font font = Tk_GetFont(it, tkwin, "Helvetica 10");
    Tcl_DString name;
    Tcl_DStringInit(&name);
    int points = Tk_PostscriptFontName(font, &name);
    if (!prepass) printf("font name: %d, points: %d\n", Tcl_DStringLength(&name) > 0, points);
    Tcl_DStringFree(&name);
    double box[8] = {0, 0, 40, 0, 40, 20, 0, 20};
    Tk_PostscriptPath(it, ps, box, 4);
    if (!prepass) printf("y of 0: %g\n", Tk_PostscriptY(0, ps));
    XColor *blue = Tk_GetColor(it, tkwin, "blue");
    int r = Tk_PostscriptColor(it, ps, blue);
    Pixmap gray = Tk_GetBitmap(it, tkwin, "gray25");
    if (r == TCL_OK) r = Tk_PostscriptStipple(it, tkwin, ps, gray);
    if (r == TCL_OK) r = Tk_PostscriptBitmap(it, tkwin, ps, gray, 0, 0, 16, 16);
    if (r == TCL_OK) r = Tk_PostscriptFont(it, ps, font);
    unsigned char px[12] = {255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255};
    Tk_PhotoImageBlock b = {px, 2, 2, 6, 3, {0, 1, 2, -1}};
    if (r == TCL_OK) r = Tk_PostscriptPhoto(it, &b, ps, 2, 2);
    Tk_Image photo = Tk_GetImage(it, tkwin, "p", NULL, NULL);
    if (r == TCL_OK) r = Tk_PostscriptImage(photo, it, tkwin, ps, 0, 0, 2, 2, prepass);
    Tk_FreeImage(photo);
    Tk_FreeBitmap(Tk_Display(tkwin), gray);
    Tk_FreeColor(blue);
    Tk_FreeFont(font);
    return r;
}

static Tk_ImageType badgeType = {
    "badge", badgeCreate, badgeGet, badgeDisplay, badgeFree, badgeDelete, badgePs, NULL, NULL};

static int has(const char *ps, const char *s) {
    return strstr(ps, s) != NULL;
}

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_CreateImageType(&badgeType);
    Tcl_Eval(it, "image create photo p -width 2 -height 2; p put red -to 0 0 2 2");
    Tcl_Eval(it, "image create badge b; canvas .c -width 100 -height 60; pack .c");
    Tcl_Eval(it, ".c create image 50 30 -image b; update");
    int r = Tcl_Eval(it, ".c postscript");
    const char *ps = Tcl_GetStringResult(it);
    printf("postscript: %d\n", r);
    printf("path: %d, color: %d, stipple: %d, bitmap: %d, font: %d, photo: %d\n",
        has(ps, "lineto"), has(ps, "setrgbcolor"), has(ps, "StippleFill"), has(ps, "imagemask"),
        has(ps, "findfont"), has(ps, "colorimage") || has(ps, " image"));
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
font name: 1, points: 10
y of 0: 62
postscript: 0
path: 1, color: 1, stipple: 1, bitmap: 1, font: 1, photo: 1
```

## `Tk_PostscriptFontName`

**Not in libztk yet.**

```c
int Tk_PostscriptFontName(Tk_Font tkfont, Tcl_DString *dsPtr);
```

Appends to DSPTR the name of the PostScript font nearest to TKFONT, such as `Helvetica-Bold` for a bold Helvetica, or the family with its spaces removed for a font with no standard PostScript name. It gives the size in points.

**Memory.** The caller inits and frees DSPTR.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PostscriptPath`

**Not in libztk yet.**

```c
void Tk_PostscriptPath(Tcl_Interp *interp, Tk_PostscriptInfo psInfo,
        double *coordPtr, int numPoints);
```

Appends to the result of INTERP a path through the points, as `Tk_CanvasPsPath` does. PSINFO is the state of the `postscript` command that Tk passes to the postscript proc of an image type.

**Memory.** The caller owns the points.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PostscriptY`

**Not in libztk yet.**

```c
double Tk_PostscriptY(double y, Tk_PostscriptInfo psInfo);
```

Converts a Y of the canvas to the Y of PostScript, as `Tk_CanvasPsY` does: the height of the area less Y.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PostscriptColor`

**Not in libztk yet.**

```c
int Tk_PostscriptColor(Tcl_Interp *interp, Tk_PostscriptInfo psInfo,
        XColor *colorPtr);
```

Appends the PostScript that sets the color, as `Tk_CanvasPsColor` does, with the option `-colormode` and `-colormap` of `postscript`.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when an entry of `-colormap` is bad.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PostscriptStipple`

**Not in libztk yet.**

```c
int Tk_PostscriptStipple(Tcl_Interp *interp, Tk_Window tkwin,
        Tk_PostscriptInfo psInfo, Pixmap bitmap);
```

Appends the PostScript that fills the current path with the stipple, as `Tk_CanvasPsStipple` does.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when Tk cannot read the bitmap.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PostscriptBitmap`

**Not in libztk yet.**

```c
int Tk_PostscriptBitmap(Tcl_Interp *interp, Tk_Window tkwin,
        Tk_PostscriptInfo psInfo, Pixmap bitmap, int startX, int startY,
        int width, int height);
```

Appends the data of an `imagemask` of a part of the bitmap, as `Tk_CanvasPsBitmap` does.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when Tk cannot read the bitmap.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PostscriptFont`

**Not in libztk yet.**

```c
int Tk_PostscriptFont(Tcl_Interp *interp, Tk_PostscriptInfo psInfo, Tk_Font font);
```

Appends the PostScript that selects the font, as `Tk_CanvasPsFont` does, with the option `-fontmap` of `postscript`.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when an entry of `-fontmap` is bad.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PostscriptPhoto`

**Not in libztk yet.**

```c
int Tk_PostscriptPhoto(Tcl_Interp *interp, Tk_PhotoImageBlock *blockPtr,
        Tk_PostscriptInfo psInfo, int width, int height);
```

Appends the PostScript of WIDTH by HEIGHT pixels of the block, as an image in color, in gray, or in mono by the option `-colormode` of `postscript`. The photo image type uses it.

**Memory.** The caller owns the block.

**Errors.** `TCL_ERROR` with a message in INTERP when the block is too large for one image of PostScript.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PostscriptImage`

**Not in libztk yet.**

```c
int Tk_PostscriptImage(Tk_Image image, Tcl_Interp *interp, Tk_Window tkwin,
        Tk_PostscriptInfo psinfo, int x, int y, int width, int height, int prepass);
```

Appends the PostScript of a part of IMAGE: the postscript proc of its type, or for a type with none, the pixels of its window as `Tk_PostscriptPhoto` writes them. The canvas image item calls it. PREPASS is 1 in the first pass of `postscript`, which only gathers the fonts.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP from the proc of the type.

**Versions.** Tk 8.6, 9.0, and 9.1.
