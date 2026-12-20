# The Tk C API: values of options

The functions that read the values of the options of Tk from strings, and give a value its name back: distances, colors, reliefs, anchors, justifications, and the unique strings of Tk. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <stdlib.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window win = Tk_MainWindow(it);
    int px;
    Tk_GetPixels(it, win, "12", &px);
    printf("12: %d\n", px);
    Tcl_Eval(it, "winfo pixels . 1i");
    Tk_GetPixels(it, win, "1i", &px);
    printf("1i: %s\n", px == atoi(Tcl_GetStringResult(it)) ? "as winfo pixels" : "?");
    printf("bad pixels: %s\n", Tk_GetPixels(it, win, "big", &px) == TCL_ERROR && Tcl_StringMatch(Tcl_GetStringResult(it), "*screen distance*\"big\"") ? "error" : "?");
    XColor *c = Tk_GetColor(it, win, "#ff8000");
    printf("color: %04x %04x %04x %s\n", c->red, c->green, c->blue, Tk_NameOfColor(c));
    Tk_FreeColor(c);
    int relief;
    Tk_GetRelief(it, "sunk", &relief);
    printf("relief: %s\n", Tk_NameOfRelief(relief));
    Tk_Anchor anchor;
    Tk_GetAnchor(it, "ne", &anchor);
    printf("anchor: %s\n", Tk_NameOfAnchor(anchor));
    Tk_Justify justify;
    Tk_GetJustify(it, "center", &justify);
    printf("justify: %s\n", Tk_NameOfJustify(justify));
    printf("uid: %d\n", Tk_GetUid("hello") == Tk_GetUid("hello"));
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
12: 12
1i: as winfo pixels
bad pixels: error
color: ffff 8080 0000 #ff8000
relief: sunken
anchor: ne
justify: center
uid: 1
```

## `Tk_GetPixels`

**Not in libztk yet.**

```c
int Tk_GetPixels(Tcl_Interp *interp, Tk_Window tkwin, const char *string,
        int *intPtr);
```

Reads a screen distance, such as `12`, `2c`, or `1i`, and puts its pixels on the screen of TKWIN in INTPTR, as `winfo pixels` does. `Tk_GetPixelsFromObj` reads a `Tcl_Obj`.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in the result. Tk 8.6 says `bad screen distance "big"`, and Tk 9 says `expected screen distance but got "big"`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetColor`

**Not in libztk yet.**

```c
XColor *Tk_GetColor(Tcl_Interp *interp, Tk_Window tkwin, Tk_Uid name);
```

Gives the color of NAME, a name such as `red` or a form such as `#ff8000`, on the screen of TKWIN. The fields of an `XColor` have 16 bits: `ff` becomes `ffff`. `Tk_NameOfColor` gives the name back. `Tk_AllocColorFromObj` reads a `Tcl_Obj`.

**Memory.** Each call takes a reference. `Tk_FreeColor` drops it.

**Errors.** NULL, with a message in the result, for a name that is not a color.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetRelief, Tk_NameOfRelief`

**Not in libztk yet.**

```c
int Tk_GetRelief(Tcl_Interp *interp, const char *name, int *reliefPtr);
const char *Tk_NameOfRelief(int relief);
```

Read a relief and give its name. A unique start of a name is enough: `sunk` is `sunken`.

**Memory.** Tk owns the names.

**Errors.** `TCL_ERROR` with a message in the result for a name that is not a relief.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetAnchor, Tk_NameOfAnchor`

**Not in libztk yet.**

```c
int Tk_GetAnchor(Tcl_Interp *interp, const char *string, Tk_Anchor *anchorPtr);
const char *Tk_NameOfAnchor(Tk_Anchor anchor);
```

Read an anchor, such as `n`, `ne`, or `center`, and give its name.

**Memory.** Tk owns the names.

**Errors.** `TCL_ERROR` with a message in the result.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetJustify, Tk_NameOfJustify`

**Not in libztk yet.**

```c
int Tk_GetJustify(Tcl_Interp *interp, const char *string, Tk_Justify *justifyPtr);
const char *Tk_NameOfJustify(Tk_Justify justify);
```

Read `left`, `right`, or `center`, and give its name.

**Memory.** Tk owns the names.

**Errors.** `TCL_ERROR` with a message in the result.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetUid`

**Not in libztk yet.**

```c
Tk_Uid Tk_GetUid(const char *string);
```

Gives the unique copy of STRING: two calls with equal strings give the same pointer, so C code compares two uids with `==`.

**Memory.** Tk owns the copy, which lives as long as the program.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
