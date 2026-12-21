# The Tk C API: image types and photo formats

The functions that add a type of image, such as `bitmap` and `photo`, and a file format of photo images, such as `png`. The example makes a type `swatch` and a format `rgbtext`, the pixels as numbers. [Images in a widget](images.md) has the functions that show an image, and [Photo images](photo.md) the pixels of a photo. libztk does not have these yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page but the two old forms:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <tk.h>

/* An image type "swatch": a square of one color, with -size and -color. */
typedef struct {
    Tk_ImageMaster model;
    int size;
    char color[32];
} Swatch;

static int swatchConfigure(Tcl_Interp *it, Swatch *s, int objc, Tcl_Obj *const objv[]) {
    for (int i = 0; i + 1 < objc; i += 2) {
        const char *opt = Tcl_GetString(objv[i]);
        if (strcmp(opt, "-size") == 0) {
            if (Tcl_GetIntFromObj(it, objv[i + 1], &s->size) != TCL_OK) return TCL_ERROR;
        } else if (strcmp(opt, "-color") == 0) {
            snprintf(s->color, sizeof s->color, "%s", Tcl_GetString(objv[i + 1]));
        } else {
            Tcl_SetObjResult(it, Tcl_ObjPrintf("unknown option \"%s\"", opt));
            return TCL_ERROR;
        }
    }
    Tk_ImageChanged(s->model, 0, 0, s->size, s->size, s->size, s->size);
    return TCL_OK;
}

static int swatchCmd(ClientData cd, Tcl_Interp *it, int objc, Tcl_Obj *const objv[]) {
    if (objc >= 2 && strcmp(Tcl_GetString(objv[1]), "configure") == 0) {
        return swatchConfigure(it, cd, objc - 2, objv + 2);
    }
    Tcl_SetResult(it, "use configure", TCL_STATIC);
    return TCL_ERROR;
}

static int swatchCreate(Tcl_Interp *it, const char *name, int objc, Tcl_Obj *const objv[],
        const Tk_ImageType *type, Tk_ImageMaster model, ClientData *cdPtr) {
    Swatch *s = (Swatch *)ckalloc(sizeof(Swatch));
    s->model = model;
    s->size = 8;
    strcpy(s->color, "red");
    Tcl_CreateObjCommand(it, name, swatchCmd, s, NULL);
    if (swatchConfigure(it, s, objc, objv) != TCL_OK) {
        ckfree((char *)s);
        return TCL_ERROR;
    }
    *cdPtr = s;
    return TCL_OK;
}

/* Each widget that shows the image gets an instance: here the model. */
static ClientData swatchGet(Tk_Window tkwin, ClientData model) {
    return model;
}

static void swatchDisplay(ClientData inst, Display *dpy, Drawable d, int ix, int iy, int w, int h,
        int dx, int dy) {
}

static void swatchFree(ClientData inst, Display *dpy) {
}

static void swatchDelete(ClientData model) {
    printf("deleted\n");
    ckfree((char *)model);
}

static Tk_ImageType swatchType = {
    "swatch", swatchCreate, swatchGet, swatchDisplay, swatchFree, swatchDelete, NULL, NULL, NULL};

/* A photo format "rgbtext": "W H r g b r g b ...", as text. */
static int textMatch(Tcl_Obj *data, Tcl_Obj *format, int *w, int *h, Tcl_Interp *it) {
    return sscanf(Tcl_GetString(data), "%d %d", w, h) == 2 && *w > 0 && *h > 0;
}

static int textRead(Tcl_Interp *it, Tcl_Obj *data, Tcl_Obj *format, Tk_PhotoHandle ph,
        int dx, int dy, int w, int h, int sx, int sy) {
    int W, H, n;
    const char *p = Tcl_GetString(data);
    sscanf(p, "%d %d%n", &W, &H, &n);
    p += n;
    unsigned char *px = (unsigned char *)ckalloc(W * H * 3);
    for (int i = 0; i < W * H * 3; i++) px[i] = (unsigned char)strtol(p, (char **)&p, 10);
    Tk_PhotoImageBlock b = {px, W, H, W * 3, 3, {0, 1, 2, -1}};
    if (Tk_PhotoExpand(it, ph, dx + w, dy + h) != TCL_OK) {
        ckfree((char *)px);
        return TCL_ERROR;
    }
    int r = Tk_PhotoPutBlock(it, ph, &b, dx, dy, w, h, TK_PHOTO_COMPOSITE_SET);
    ckfree((char *)px);
    return r;
}

static int textWrite(Tcl_Interp *it, Tcl_Obj *format, Tk_PhotoImageBlock *b) {
    Tcl_Obj *o = Tcl_ObjPrintf("%d %d", b->width, b->height);
    for (int y = 0; y < b->height; y++)
        for (int x = 0; x < b->width; x++)
            for (int c = 0; c < 3; c++)
                Tcl_AppendPrintfToObj(o, " %d",
                    b->pixelPtr[y * b->pitch + x * b->pixelSize + b->offset[c]]);
    Tcl_SetObjResult(it, o);
    return TCL_OK;
}

static Tk_PhotoImageFormat textFormat = {
    "rgbtext", NULL, textMatch, NULL, textRead, NULL, textWrite, NULL};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_CreateImageType(&swatchType);
    Tk_CreatePhotoImageFormat(&textFormat);
    Tcl_Eval(it, "image create swatch sw -size 12 -color blue");
    printf("types: %s\n", (Tcl_Eval(it, "lsearch -inline [image types] swatch"), Tcl_GetStringResult(it)));
    printf("size: %s\n", (Tcl_Eval(it, "list [image width sw] [image height sw]"), Tcl_GetStringResult(it)));
    Tcl_Eval(it, "sw configure -size 20");
    printf("after configure: %s\n", (Tcl_Eval(it, "image width sw"), Tcl_GetStringResult(it)));
    const Tk_ImageType *type;
    Swatch *s = Tk_GetImageMasterData(it, "sw", &type);
    printf("model data: %s %s\n", type->name, s->color);
    Tk_Image im = Tk_GetImage(it, Tk_MainWindow(it), "sw", NULL, NULL);
    printf("name: %s\n", Tk_NameOfImage(s->model));
    Tk_FreeImage(im);
    Tk_DeleteImage(it, "sw");
    printf("exists: %s\n", (Tcl_Eval(it, "lsearch [image names] sw"), Tcl_GetStringResult(it)));
    int r = Tcl_Eval(it, "image create photo p -data {2 1 255 0 0 0 0 255}");
    printf("photo: %d %s\n", r, (Tcl_Eval(it, "list [image width p] [p get 1 0]"), Tcl_GetStringResult(it)));
    printf("data: %s\n", (Tcl_Eval(it, "p data -format rgbtext"), Tcl_GetStringResult(it)));
    Tk_PhotoHandle ph = Tk_FindPhoto(it, "p");
    Tk_DitherPhoto(ph, 0, 0, 2, 1);
    printf("dithered\n");
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
types: swatch
size: 12 12
after configure: 20
model data: swatch blue
name: sw
deleted
exists: -1
photo: 0 2 {0 0 255}
data: 2 1 255 0 0 0 0 255
dithered
```

## `Tk_CreateImageType`

**Not in libztk yet.**

```c
void Tk_CreateImageType(const Tk_ImageType *typePtr);
```

Adds an image type, so that `image create NAME` makes one and `image types` lists it. `createProc` makes the model of an image and its command; `getProc` gives an instance for each widget that shows it; `displayProc` draws a part of it; `freeProc` frees an instance; `deleteProc` frees the model; `postscriptProc` writes it for the canvas, or NULL for none.

**Memory.** Tk keeps the pointer: TYPEPTR must live as long as the process.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateOldImageType`

**Not in libztk yet.**

```c
void Tk_CreateOldImageType(const Tk_ImageType *typePtr);
```

Does `Tk_CreateImageType` for a type whose `createProc` takes `argc` and `argv` strings, the form of Tk 8.2 and older. The example does not use it; write a new type with `Tcl_Obj` arguments.

**Memory.** As `Tk_CreateImageType`.

**Errors.** None. Tk 9 removed it.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_ImageChanged`

**Not in libztk yet.**

```c
void Tk_ImageChanged(Tk_ImageMaster model, int x, int y, int width, int height,
        int imageWidth, int imageHeight);
```

Tells each widget that shows the image that the area X, Y, WIDTH, HEIGHT changed, and that the image now has the size IMAGEWIDTH by IMAGEHEIGHT. `image width` gives the new size at once, and each widget redraws at idle time.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetImageMasterData`

**Not in libztk yet.**

```c
ClientData Tk_GetImageMasterData(Tcl_Interp *interp, const char *name,
        const Tk_ImageType **typePtrPtr);
```

Gives the client data that `createProc` stored for the image NAME, and stores its type. Tk 9 names it `Tk_GetImageModelData`.

**Memory.** Tk owns the type; the type owns the data.

**Errors.** NULL, with the type NULL, when no image has the name.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_NameOfImage`

**Not in libztk yet.**

```c
const char *Tk_NameOfImage(Tk_ImageMaster model);
```

Gives the name of the image of MODEL.

**Memory.** Tk owns the string while the image lives.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DeleteImage`

**Not in libztk yet.**

```c
void Tk_DeleteImage(Tcl_Interp *interp, const char *name);
```

Deletes the image NAME, as `image delete` does: its command goes, and `deleteProc` runs when the last widget stops to show it. A name with no image does nothing.

**Memory.** Tk frees the model through `deleteProc`.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreatePhotoImageFormat`

**Not in libztk yet.**

```c
void Tk_CreatePhotoImageFormat(const Tk_PhotoImageFormat *formatPtr);
```

Adds a file format of photo images. `fileMatchProc` and `stringMatchProc` say whether a file or a value of `-data` is of the format and give its size; `fileReadProc` and `stringReadProc` put its pixels into the photo; `fileWriteProc` and `stringWriteProc` write a block of pixels, for `write` and `data`. A NULL proc means that the format cannot do it. Tk tries the formats from the last added to the first.

**Memory.** Tk keeps the pointer: FORMATPTR must live as long as the process.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateOldPhotoImageFormat`

**Not in libztk yet.**

```c
void Tk_CreateOldPhotoImageFormat(const Tk_PhotoImageFormat *formatPtr);
```

Does `Tk_CreatePhotoImageFormat` for a format whose procs take strings in place of `Tcl_Obj`, the form of Tk 8.2 and older. The example does not use it.

**Memory.** As `Tk_CreatePhotoImageFormat`.

**Errors.** None. Tk 9 removed it.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DitherPhoto`

**Not in libztk yet.**

```c
void Tk_DitherPhoto(Tk_PhotoHandle handle, int x, int y, int width, int height);
```

Dithers the area of the photo again for each display with a palette of few colors. A format calls it after it puts the pixels of an image in several blocks, so that the dither of the whole area is right. On a true color display it does nothing visible.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
