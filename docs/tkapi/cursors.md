# The Tk C API: bitmaps and cursors

The functions of the bitmaps of depth 1 that a widget shows with `-bitmap` or uses as a stipple, and of the cursors of `-cursor`. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

static const unsigned char bits[] = {0x18, 0x3c, 0x7e, 0xff, 0xff, 0x7e, 0x3c, 0x18};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Tk_DefineBitmap(it, "diamond", (const char *)bits, 8, 8);
    Pixmap d = Tk_GetBitmap(it, top, "diamond");
    int w, h;
    Tk_SizeOfBitmap(Tk_Display(top), d, &w, &h);
    printf("diamond: %s %dx%d\n", Tk_NameOfBitmap(Tk_Display(top), d), w, h);
    Tcl_Eval(it, "label .l -bitmap diamond; winfo reqwidth .l");
    printf("label width: %s\n", Tcl_GetStringResult(it));
    Tcl_Obj *o = Tcl_NewStringObj("gray50", -1);
    Tcl_IncrRefCount(o);
    Pixmap g = Tk_AllocBitmapFromObj(it, top, o);
    Tk_SizeOfBitmap(Tk_Display(top), g, &w, &h);
    printf("gray50: %dx%d same: %d\n", w, h, Tk_GetBitmapFromObj(top, o) == g);
    Pixmap f = Tk_GetBitmapFromData(it, top, bits, 8, 8);
    printf("from data: %d\n", f != None);
    Tk_FreeBitmap(Tk_Display(top), f);
    Tk_FreeBitmapFromObj(top, o);
    Tcl_DecrRefCount(o);
    Tk_FreeBitmap(Tk_Display(top), d);
    Tk_Cursor c = Tk_GetCursor(it, top, "watch");
    printf("cursor: %s\n", Tk_NameOfCursor(Tk_Display(top), c));
    Tk_DefineCursor(top, c);
    Tk_UndefineCursor(top);
    Tcl_Obj *co = Tcl_NewStringObj("crosshair", -1);
    Tcl_IncrRefCount(co);
    Tk_Cursor cc = Tk_AllocCursorFromObj(it, top, co);
    printf("obj cursor: %s same: %d\n", Tk_NameOfCursor(Tk_Display(top), cc),
        Tk_GetCursorFromObj(top, co) == cc);
    Tk_Cursor dc = Tk_GetCursorFromData(it, top, (const char *)bits, (const char *)bits,
        8, 8, 4, 4, Tk_GetUid("red"), Tk_GetUid("white"));
    printf("data cursor: %d\n", dc != None);
    Tk_FreeCursor(Tk_Display(top), dc);
    Tk_FreeCursorFromObj(top, co);
    Tcl_DecrRefCount(co);
    Tk_FreeCursor(Tk_Display(top), c);
    printf("bad name: %d\n", Tk_GetCursor(it, top, "nosuch") == None);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
diamond: diamond 8x8
label width: 10
gray50: 16x16 same: 1
from data: 1
cursor: watch
obj cursor: crosshair same: 1
data cursor: 1
bad name: 1
```

## `Tk_DefineBitmap`

**Not in libztk yet.**

```c
int Tk_DefineBitmap(Tcl_Interp *interp, const char *name, const void *source,
        int width, int height);
```

Gives the name NAME to the bitmap of SOURCE, WIDTH by HEIGHT, so that `Tk_GetBitmap` and the option `-bitmap` find it. SOURCE has the form of an XBM file: rows of bytes, the low bit first.

**Memory.** Tk keeps the pointer, not a copy: SOURCE must live as long as the application. A static array is the usual form.

**Errors.** `TCL_ERROR` with a message in INTERP when NAME has a bitmap already.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetBitmap`

**Not in libztk yet.**

```c
Pixmap Tk_GetBitmap(Tcl_Interp *interp, Tk_Window tkwin, const char *info);
```

Gives a bitmap of depth 1 for the screen of TKWIN. INFO is a name of `Tk_DefineBitmap`, a built-in name such as `gray50` or `question`, or `@` and the path of an XBM file. Tk shares one bitmap between the calls with the same INFO.

**Memory.** Each call holds a reference. Free it with `Tk_FreeBitmap`.

**Errors.** `None` with a message in INTERP when INFO names no bitmap or the file cannot be read.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_AllocBitmapFromObj`

**Not in libztk yet.**

```c
Pixmap Tk_AllocBitmapFromObj(Tcl_Interp *interp, Tk_Window tkwin, Tcl_Obj *objPtr);
```

Does `Tk_GetBitmap` with the value of OBJPTR, and keeps the bitmap in its internal form.

**Memory.** Each call holds a reference. Free it with `Tk_FreeBitmapFromObj`.

**Errors.** `None` with a message in INTERP, as `Tk_GetBitmap`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetBitmapFromObj`

**Not in libztk yet.**

```c
Pixmap Tk_GetBitmapFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Gives the bitmap that an earlier `Tk_AllocBitmapFromObj` made for OBJPTR, with no new reference.

**Memory.** It adds no reference.

**Errors.** None. A value with no bitmap of the screen is a fault of the caller: Tk panics.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetBitmapFromData`

**Not in libztk yet.**

```c
Pixmap Tk_GetBitmapFromData(Tcl_Interp *interp, Tk_Window tkwin,
        const void *source, int width, int height);
```

Gives a bitmap of the bytes of SOURCE with no name to define. A second call with the same SOURCE pointer and size gives the same bitmap.

**Memory.** Each call holds a reference. Free it with `Tk_FreeBitmap`. Tk keeps the pointer as the key of the bitmap.

**Errors.** None in practice.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_NameOfBitmap`

**Not in libztk yet.**

```c
const char *Tk_NameOfBitmap(Display *display, Pixmap bitmap);
```

Gives the INFO string that made BITMAP.

**Memory.** Tk owns the string.

**Errors.** None. A bitmap that Tk did not make is a fault of the caller: Tk panics.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SizeOfBitmap`

**Not in libztk yet.**

```c
void Tk_SizeOfBitmap(Display *display, Pixmap bitmap, int *widthPtr, int *heightPtr);
```

Stores the width and the height of a bitmap of Tk.

**Memory.** The caller owns the two ints.

**Errors.** None. A bitmap that Tk did not make is a fault of the caller: Tk panics.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeBitmap`

**Not in libztk yet.**

```c
void Tk_FreeBitmap(Display *display, Pixmap bitmap);
```

Drops a reference of `Tk_GetBitmap` or `Tk_GetBitmapFromData`.

**Memory.** One call for each get.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeBitmapFromObj`

**Not in libztk yet.**

```c
void Tk_FreeBitmapFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Drops a reference of `Tk_AllocBitmapFromObj`.

**Memory.** One call for each alloc.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetCursor`

**Not in libztk yet.**

```c
Tk_Cursor Tk_GetCursor(Tcl_Interp *interp, Tk_Window tkwin, Tk_Uid string);
```

Gives a cursor for the display of TKWIN in a form of the option `-cursor`: a name of the cursor font such as `watch`, with an optional foreground and background, or `@` and a source file and a mask file.

**Memory.** Each call holds a reference. Free it with `Tk_FreeCursor`.

**Errors.** `None` with a message in INTERP when STRING names no cursor; Tk 8.6 on X11 may leave the message empty.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_AllocCursorFromObj`

**Not in libztk yet.**

```c
Tk_Cursor Tk_AllocCursorFromObj(Tcl_Interp *interp, Tk_Window tkwin, Tcl_Obj *objPtr);
```

Does `Tk_GetCursor` with the value of OBJPTR, and keeps the cursor in its internal form.

**Memory.** Each call holds a reference. Free it with `Tk_FreeCursorFromObj`.

**Errors.** `None`, as `Tk_GetCursor`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetCursorFromObj`

**Not in libztk yet.**

```c
Tk_Cursor Tk_GetCursorFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Gives the cursor that an earlier `Tk_AllocCursorFromObj` made for OBJPTR, with no new reference.

**Memory.** It adds no reference.

**Errors.** `None` when the value has no cursor on the display.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetCursorFromData`

**Not in libztk yet.**

```c
Tk_Cursor Tk_GetCursorFromData(Tcl_Interp *interp, Tk_Window tkwin,
        const char *source, const char *mask, int width, int height,
        int xHot, int yHot, Tk_Uid fg, Tk_Uid bg);
```

Gives a cursor of the bitmaps SOURCE and MASK, WIDTH by HEIGHT, with the hot spot XHOT and YHOT, in the colors FG and BG.

**Memory.** Each call holds a reference. Free it with `Tk_FreeCursor`.

**Errors.** `None` with a message in INTERP when FG or BG is not a color.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_NameOfCursor`

**Not in libztk yet.**

```c
const char *Tk_NameOfCursor(Display *display, Tk_Cursor cursor);
```

Gives the string that made CURSOR.

**Memory.** Tk owns the string.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeCursor`

**Not in libztk yet.**

```c
void Tk_FreeCursor(Display *display, Tk_Cursor cursor);
```

Drops a reference of `Tk_GetCursor` or `Tk_GetCursorFromData`.

**Memory.** One call for each get.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeCursorFromObj`

**Not in libztk yet.**

```c
void Tk_FreeCursorFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Drops a reference of `Tk_AllocCursorFromObj`.

**Memory.** One call for each alloc.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DefineCursor`

**Not in libztk yet.**

```c
void Tk_DefineCursor(Tk_Window window, Tk_Cursor cursor);
```

Shows CURSOR while the pointer is in WINDOW, as the option `-cursor` does.

**Memory.** The caller keeps the cursor while the window uses it.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_UndefineCursor`

**Not in libztk yet.**

```c
void Tk_UndefineCursor(Tk_Window window);
```

Removes the cursor of WINDOW, so that it shows the cursor of its parent.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
