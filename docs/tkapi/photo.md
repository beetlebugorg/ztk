# The Tk C API: photo images

The functions that read and write the pixels of a photo image from C. A photo is the image of `image create photo`; C code finds it by name and gets a handle. Each example is a whole program, checked on Tk and on libztk as [the index](README.md) tells.

## `Tk_FindPhoto`

```c
Tk_PhotoHandle Tk_FindPhoto(Tcl_Interp *interp, const char *imageName);
```

Gives the handle of the photo IMAGENAME, or NULL when no photo has that name.

**Memory.** Tk owns the photo. The handle is valid until `image delete`.

**Errors.** NULL. The result of INTERP stays the same.

**Versions.** Tk 8.6, 9.0, and 9.1.

<!-- tkapi example -->
```c
#include <stdio.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tcl_Eval(it, "image create photo p -width 4 -height 3");
    Tk_PhotoHandle h = Tk_FindPhoto(it, "p");
    int w, ht;
    Tk_PhotoGetSize(h, &w, &ht);
    printf("p: %dx%d\n", w, ht);
    printf("q: %s\n", Tk_FindPhoto(it, "q") == NULL ? "NULL" : "?");
    Tk_PhotoSetSize(it, h, 8, 2);
    Tk_PhotoGetSize(h, &w, &ht);
    printf("set: %dx%d\n", w, ht);
    Tk_PhotoExpand(it, h, 5, 6);
    Tk_PhotoGetSize(h, &w, &ht);
    printf("expand: %dx%d\n", w, ht);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
p: 4x3
q: NULL
set: 8x2
expand: 8x2
```

## `Tk_PhotoGetSize`

```c
void Tk_PhotoGetSize(Tk_PhotoHandle handle, int *widthPtr, int *heightPtr);
```

Puts the width and the height of the photo in WIDTHPTR and HEIGHTPTR. The example of `Tk_FindPhoto` shows it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PhotoSetSize`

```c
int Tk_PhotoSetSize(Tcl_Interp *interp, Tk_PhotoHandle handle,
        int width, int height);
```

Sets the size of the photo, as the options `-width` and `-height` do. A size of 0 lets that side grow with the pixels that a put gives. The example of `Tk_FindPhoto` shows it.

**Memory.** Tk owns the pixels.

**Errors.** `TCL_ERROR` with a message in the result of INTERP, when INTERP is not NULL and the memory runs out.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PhotoExpand`

```c
int Tk_PhotoExpand(Tcl_Interp *interp, Tk_PhotoHandle handle,
        int width, int height);
```

Makes the photo at least WIDTH by HEIGHT. A side with a size that the options or `Tk_PhotoSetSize` set does not grow: in the example of `Tk_FindPhoto`, the photo stays 8x2.

**Memory.** Tk owns the pixels.

**Errors.** As `Tk_PhotoSetSize`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PhotoPutBlock`

```c
int Tk_PhotoPutBlock(Tcl_Interp *interp, Tk_PhotoHandle handle,
        Tk_PhotoImageBlock *blockPtr, int x, int y,
        int width, int height, int compRule);
```

Copies the pixels of BLOCKPTR into the photo at X and Y. A `Tk_PhotoImageBlock` gives the pointer to the pixels, the width and the height, the pitch (the bytes of a row), the bytes of a pixel, and the offsets of red, green, blue, and alpha in a pixel. The photo grows to hold the block unless its size is set. COMPRULE is `TK_PHOTO_COMPOSITE_SET`, which copies each pixel, or `TK_PHOTO_COMPOSITE_OVERLAY`, which draws the block over the photo with its alpha.

**Memory.** The caller owns the block. Tk copies the pixels.

**Errors.** As `Tk_PhotoSetSize`.

**Versions.** Tk 8.6, 9.0, and 9.1.

<!-- tkapi example -->
```c
#include <stdio.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tcl_Eval(it, "image create photo p");
    Tk_PhotoHandle h = Tk_FindPhoto(it, "p");
    unsigned char px[2 * 2 * 4] = {
        255, 0, 0, 255,   0, 255, 0, 255,
        0, 0, 255, 255,   255, 255, 255, 255,
    };
    Tk_PhotoImageBlock b = {px, 2, 2, 8, 4, {0, 1, 2, 3}};
    Tk_PhotoPutBlock(it, h, &b, 0, 0, 2, 2, TK_PHOTO_COMPOSITE_SET);
    Tcl_Eval(it, "list [image width p] [image height p] [p get 1 0] [p get 0 1]");
    printf("%s\n", Tcl_GetStringResult(it));
    Tk_PhotoImageBlock g;
    Tk_PhotoGetImage(h, &g);
    printf("get: %dx%d pitch %d size %d\n", g.width, g.height, g.pitch, g.pixelSize);
    printf("pixel 1,1: %d %d %d\n", g.pixelPtr[g.pitch + g.pixelSize], g.pixelPtr[g.pitch + g.pixelSize + 1], g.pixelPtr[g.pitch + g.pixelSize + 2]);
    Tk_PhotoPutZoomedBlock(it, h, &b, 0, 0, 4, 4, 2, 2, 1, 1, TK_PHOTO_COMPOSITE_SET);
    Tcl_Eval(it, "list [image width p] [p get 3 0] [p get 0 3]");
    printf("zoom: %s\n", Tcl_GetStringResult(it));
    Tk_PhotoBlank(h);
    Tcl_Eval(it, "list [image width p] [p transparency get 0 0]");
    printf("blank: %s\n", Tcl_GetStringResult(it));
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
2 2 {0 255 0} {0 0 255}
get: 2x2 pitch 8 size 4
pixel 1,1: 255 255 255
zoom: 4 {0 255 0} {0 0 255}
blank: 4 1
```

## `Tk_PhotoGetImage`

```c
int Tk_PhotoGetImage(Tk_PhotoHandle handle, Tk_PhotoImageBlock *blockPtr);
```

Fills BLOCKPTR with the pixels of the photo: 4 bytes a pixel, red, green, blue, and alpha. Gives 1. The example of `Tk_PhotoPutBlock` reads a pixel with it.

**Memory.** Tk owns the pixels. The pointer is valid until the next change of the photo.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PhotoPutZoomedBlock`

```c
int Tk_PhotoPutZoomedBlock(Tcl_Interp *interp, Tk_PhotoHandle handle,
        Tk_PhotoImageBlock *blockPtr, int x, int y, int width, int height,
        int zoomX, int zoomY, int subsampleX, int subsampleY, int compRule);
```

`Tk_PhotoPutBlock` with a zoom and a subsample on each axis, as `copy -zoom` and `-subsample` do. In the example of `Tk_PhotoPutBlock`, the zoom of 2 makes the 2x2 block 4x4.

**Memory.** As `Tk_PhotoPutBlock`.

**Errors.** As `Tk_PhotoSetSize`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PhotoBlank`

```c
void Tk_PhotoBlank(Tk_PhotoHandle handle);
```

Makes each pixel of the photo clear, as `blank` does. The size stays. The example of `Tk_PhotoPutBlock` shows it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
