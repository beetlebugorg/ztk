# The Tk C API: images in a widget

The functions that a widget of C uses to show an image of any type: it gets an instance of the image for a window, hears when the image changes, and frees the instance. [Photo images](photo.md) has the functions of the pixels of a photo. libztk does not have these functions yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

static void changed(ClientData data, int x, int y, int w, int h, int imgW, int imgH) {
    printf("%s changed: %d %d %d %d, image %dx%d\n", (const char *)data, x, y, w, h, imgW, imgH);
}

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window win = Tk_MainWindow(it);
    Tcl_Eval(it, "image create photo p -width 30 -height 20");
    Tk_Image img = Tk_GetImage(it, win, "p", changed, "user");
    int w, h;
    Tk_SizeOfImage(img, &w, &h);
    printf("size: %dx%d\n", w, h);
    Tcl_Eval(it, "p put red -to 2 3 6 5");
    Tcl_Eval(it, "image inuse p");
    printf("inuse: %s\n", Tcl_GetStringResult(it));
    printf("nope: %s\n", Tk_GetImage(it, win, "nope", changed, NULL) == NULL && Tcl_StringMatch(Tcl_GetStringResult(it), "image \"nope\" do*t exist") ? "no such image" : "?");
    Tk_FreeImage(img);
    Tcl_Eval(it, "image inuse p");
    printf("inuse after free: %s\n", Tcl_GetStringResult(it));
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
size: 30x20
user changed: 2 3 4 2, image 30x20
inuse: 1
nope: no such image
inuse after free: 0
```

## `Tk_GetImage`

**Not in libztk yet.**

```c
Tk_Image Tk_GetImage(Tcl_Interp *interp, Tk_Window tkwin, const char *name,
        Tk_ImageChangedProc *changeProc, ClientData clientData);
```

Gives an instance of the image NAME for TKWIN. Tk calls CHANGEPROC with CLIENTDATA when a part of the image changes: the X, Y, width, and height of the part, and the size of the image. In the example, `put` of the rows 3 and 4 and the columns 2 to 5 gives that box. While an instance exists, `image inuse` gives 1.

**Memory.** `Tk_FreeImage` frees the instance. The caller owns CLIENTDATA.

**Errors.** NULL, with a message in the result, when no image has that name. Tk 8.6 says `doesn't exist` and Tk 9 says `does not exist`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SizeOfImage`

**Not in libztk yet.**

```c
void Tk_SizeOfImage(Tk_Image image, int *widthPtr, int *heightPtr);
```

Puts the size of the image in WIDTHPTR and HEIGHTPTR.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_RedrawImage`

**Not in libztk yet.**

```c
void Tk_RedrawImage(Tk_Image image, int imageX, int imageY, int width,
        int height, Drawable drawable, int drawableX, int drawableY);
```

Draws the part of the image at IMAGEX and IMAGEY, WIDTH by HEIGHT, into DRAWABLE at DRAWABLEX and DRAWABLEY. A widget calls it in its display proc. The example does not draw.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeImage`

**Not in libztk yet.**

```c
void Tk_FreeImage(Tk_Image image);
```

Frees an instance of `Tk_GetImage`. When no instance is left, `image inuse` gives 0.

**Memory.** The handle is not valid after the call.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
