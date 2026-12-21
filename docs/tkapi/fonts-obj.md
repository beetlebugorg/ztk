# The Tk C API: font objects

The forms of the functions of [Fonts](fonts.md) that take a Tcl object, and the X id of a font. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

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
    Tcl_Obj *o = Tcl_NewStringObj("Helvetica 12 bold", -1);
    Tcl_IncrRefCount(o);
    Tk_Font f = Tk_AllocFontFromObj(it, top, o);
    printf("alloc: %s\n", Tk_NameOfFont(f));
    printf("get gives the same font: %d\n", Tk_GetFontFromObj(top, o) == f);
    printf("font id set: %d\n", Tk_FontId(f) != 0);
    Tk_FreeFontFromObj(top, o);
    Tcl_Obj *bad = Tcl_NewStringObj("{", -1);
    printf("bad: %s\n", Tk_AllocFontFromObj(it, top, bad) ? "font" : Tcl_GetStringResult(it));
    Tcl_DecrRefCount(o);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
alloc: Helvetica 12 bold
get gives the same font: 1
font id set: 1
bad: font "{" doesn't exist
```

## `Tk_AllocFontFromObj`

**Not in libztk yet.**

```c
Tk_Font Tk_AllocFontFromObj(Tcl_Interp *interp, Tk_Window tkwin, Tcl_Obj *objPtr);
```

Gives the font of the description in OBJPTR, a named font, a system font, a list of a family, a size, and styles, or an X font name, as `Tk_GetFont` does. It keeps the font in the internal form of OBJPTR, so the next call is fast.

**Memory.** Each call takes a reference that `Tk_FreeFontFromObj` or `Tk_FreeFont` drops.

**Errors.** NULL, with a message in the result of INTERP, for a bad description.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetFontFromObj`

**Not in libztk yet.**

```c
Tk_Font Tk_GetFontFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Gives the font that `Tk_AllocFontFromObj` made for OBJPTR on the display of TKWIN, with no new reference, for a widget that keeps the object of its option.

**Memory.** It takes no reference.

**Errors.** It panics when no such font is in use.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeFontFromObj`

**Not in libztk yet.**

```c
void Tk_FreeFontFromObj(Tk_Window tkwin, Tcl_Obj *objPtr);
```

Drops the reference that `Tk_AllocFontFromObj` took for OBJPTR. Tk frees the font with the last reference.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FontId`

**Not in libztk yet.**

```c
Font Tk_FontId(Tk_Font tkfont);
```

Gives the X font id of TKFONT, for the `font` field of the values of a GC. On a backend with no X fonts, it gives an id that only Tk reads.

**Memory.** The id belongs to TKFONT.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
