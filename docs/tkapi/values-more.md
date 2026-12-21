# The Tk C API: more values

The functions that parse and name more of the small values of widget options, after [Values of options](values.md): the object forms of an anchor, a justification, and a relief, a cap style, a join style, a dash pattern, a screen distance, and the words of a scroll command. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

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
    Tk_Window top = Tk_MainWindow(it);
    Tk_Anchor a; Tk_Justify j; int cap, join;
    Tk_GetAnchor(it, "ne", &a);
    Tk_GetJustify(it, "center", &j);
    Tk_GetCapStyle(it, "round", &cap);
    Tk_GetJoinStyle(it, "bevel", &join);
    printf("%s %s %s %s\n", Tk_NameOfAnchor(a), Tk_NameOfJustify(j),
           Tk_NameOfCapStyle(cap), Tk_NameOfJoinStyle(join));
    Tcl_Obj *o = Tcl_NewStringObj("sw", -1);
    Tcl_IncrRefCount(o);
    Tk_GetAnchorFromObj(it, o, &a);
    printf("from obj: %s\n", Tk_NameOfAnchor(a));
    Tcl_DecrRefCount(o);
    int r = Tk_GetJustify(it, "middle", &j);
    printf("bad: %d %s\n", r, Tcl_GetStringResult(it));
    Tk_Dash dash;
    Tk_GetDash(it, "-.", &dash);
    printf("dash count: %d\n", dash.number);
    double mm; int px;
    Tk_GetScreenMM(it, top, "1i", &mm);
    printf("1i in mm: %.1f\n", mm);
    o = Tcl_NewStringObj("1i", -1);
    Tcl_IncrRefCount(o);
    Tk_GetPixelsFromObj(it, top, o, &px);
    Tk_GetMMFromObj(it, top, o, &mm);
    Tcl_Eval(it, "winfo pixels . 1i");
    printf("pixels of 1i: %d, mm: %.1f\n", px == atoi(Tcl_GetStringResult(it)), mm);
    Tcl_DecrRefCount(o);
    const char *sargv[] = {".l", "yview", "scroll", "3", "pages"};
    double f; int n;
    int kind = Tk_GetScrollInfo(it, 5, sargv, &f, &n);
    printf("scroll: %d %d\n", kind == TK_SCROLL_PAGES, n);
    Tcl_Obj *objv[4];
    objv[0] = Tcl_NewStringObj(".l", -1); objv[1] = Tcl_NewStringObj("yview", -1);
    objv[2] = Tcl_NewStringObj("moveto", -1); objv[3] = Tcl_NewStringObj("0.25", -1);
    kind = Tk_GetScrollInfoObj(it, 4, objv, &f, &n);
    printf("moveto: %d %.2f\n", kind == TK_SCROLL_MOVETO, f);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
ne center round bevel
from obj: sw
bad: 1 bad justification "middle": must be left, right, or center
dash count: -2
1i in mm: 25.4
pixels of 1i: 1, mm: 25.4
scroll: 1 3
moveto: 1 0.25
```

## `Tk_GetAnchorFromObj`

**Not in libztk yet.**

```c
int Tk_GetAnchorFromObj(Tcl_Interp *interp, Tcl_Obj *objPtr, Tk_Anchor *anchorPtr);
```

Parses the anchor of OBJPTR as `Tk_GetAnchor` does, and keeps it in the internal form of OBJPTR for the next call.

**Memory.** The caller owns OBJPTR.

**Errors.** TCL_ERROR as `Tk_GetAnchor`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetJustifyFromObj`

**Not in libztk yet.**

```c
int Tk_GetJustifyFromObj(Tcl_Interp *interp, Tcl_Obj *objPtr, Tk_Justify *justifyPtr);
```

Parses the justification of OBJPTR as `Tk_GetJustify` does, and keeps it in OBJPTR.

**Memory.** The caller owns OBJPTR.

**Errors.** TCL_ERROR as `Tk_GetJustify`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetReliefFromObj`

**Not in libztk yet.**

```c
int Tk_GetReliefFromObj(Tcl_Interp *interp, Tcl_Obj *objPtr, int *reliefPtr);
```

Parses the relief of OBJPTR, as `Tk_GetRelief` of [Values of options](values.md) does, and keeps it in the internal form of OBJPTR for the next call.

**Memory.** The caller owns OBJPTR.

**Errors.** TCL_ERROR as `Tk_GetRelief`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetCapStyle`

**Not in libztk yet.**

```c
int Tk_GetCapStyle(Tcl_Interp *interp, const char *string, int *capPtr);
```

Parses STRING, one of `butt`, `projecting`, and `round`, the X cap styles, into *CAPPTR. It returns TCL_OK or TCL_ERROR.

**Memory.** None.

**Errors.** TCL_ERROR, with a message that lists the names in the result of INTERP.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_NameOfCapStyle`

**Not in libztk yet.**

```c
const char *Tk_NameOfCapStyle(int cap);
```

Gives the name of CAP, such as the name that the matching Get function parses.

**Memory.** The string is static.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetJoinStyle`

**Not in libztk yet.**

```c
int Tk_GetJoinStyle(Tcl_Interp *interp, const char *string, int *joinPtr);
```

Parses STRING, one of `bevel`, `miter`, and `round`, the X join styles, into *JOINPTR. It returns TCL_OK or TCL_ERROR.

**Memory.** None.

**Errors.** TCL_ERROR, with a message that lists the names in the result of INTERP.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_NameOfJoinStyle`

**Not in libztk yet.**

```c
const char *Tk_NameOfJoinStyle(int join);
```

Gives the name of JOIN, such as the name that the matching Get function parses.

**Memory.** The string is static.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetDash`

**Not in libztk yet.**

```c
int Tk_GetDash(Tcl_Interp *interp, const char *value, Tk_Dash *dash);
```

Parses the dash pattern VALUE, a list of lengths or a string of `.`, `,`, `-`, `_`, and spaces, into DASH. For a string, `dash->number` is minus the count of its characters, and the lengths come from the line width when Tk draws.

**Memory.** The pattern is in DASH or, when it is longer than its array, in memory that DASH points to; the canvas code frees it.

**Errors.** TCL_ERROR for a bad pattern.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetScreenMM`

**Not in libztk yet.**

```c
int Tk_GetScreenMM(Tcl_Interp *interp, Tk_Window tkwin, const char *string, double *doublePtr);
```

Parses the screen distance STRING, a number with an optional unit `c`, `i`, `m`, or `p`, into millimeters on the screen of TKWIN.

**Memory.** None.

**Errors.** TCL_ERROR for a bad distance.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetMMFromObj`

**Not in libztk yet.**

```c
int Tk_GetMMFromObj(Tcl_Interp *interp, Tk_Window tkwin, Tcl_Obj *objPtr, double *doublePtr);
```

Parses the distance of OBJPTR into millimeters as `Tk_GetScreenMM` does, and keeps it in OBJPTR.

**Memory.** The caller owns OBJPTR.

**Errors.** TCL_ERROR for a bad distance.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetPixelsFromObj`

**Not in libztk yet.**

```c
int Tk_GetPixelsFromObj(Tcl_Interp *interp, Tk_Window tkwin, Tcl_Obj *objPtr, int *intPtr);
```

Parses the distance of OBJPTR into whole pixels of the screen of TKWIN, rounded, as `winfo pixels` gives.

**Memory.** The caller owns OBJPTR.

**Errors.** TCL_ERROR for a bad distance.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetScrollInfo`

**Not in libztk yet.**

```c
int Tk_GetScrollInfo(Tcl_Interp *interp, int argc, const char **argv, double *dblPtr, int *intPtr);
```

Parses the words after `xview` or `yview` of a widget command, from ARGV[2]: `moveto FRACTION` gives TK_SCROLL_MOVETO and *DBLPTR, and `scroll N units` or `scroll N pages` gives TK_SCROLL_UNITS or TK_SCROLL_PAGES and *INTPTR.

**Memory.** None.

**Errors.** TK_SCROLL_ERROR, with a message in the result of INTERP.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetScrollInfoObj`

**Not in libztk yet.**

```c
int Tk_GetScrollInfoObj(Tcl_Interp *interp, int objc, Tcl_Obj *const objv[], double *dblPtr, int *intPtr);
```

The form of `Tk_GetScrollInfo` with Tcl objects.

**Memory.** The caller owns OBJV.

**Errors.** TK_SCROLL_ERROR as `Tk_GetScrollInfo`.

**Versions.** Tk 8.6, 9.0, and 9.1.
