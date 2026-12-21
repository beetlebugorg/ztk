# The Tk C API: styles and elements

The style engines of Tk 8.4: an engine has elements, each with procs that size, place, and draw it, and a style picks an engine for the widgets that ask for it. The Ttk themes do not use them. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stddef.h>
#include <stdio.h>
#include <tk.h>

/* A widget record with the one option that the element reads. */
typedef struct { Tcl_Obj *width; } Rec;

static const Tk_OptionSpec specs[] = {
    {TK_OPTION_PIXELS, "-width", "width", "Width", "3", offsetof(Rec, width), -1, 0, NULL, 0},
    {TK_OPTION_END, NULL, NULL, NULL, NULL, 0, 0, 0, NULL, 0}};

static Tk_ElementOptionSpec elemOpts[] = {
    {"-width", TK_OPTION_PIXELS}, {NULL, TK_OPTION_END}};

static int border(const Tk_OptionSpec **opts, char *rec, Tk_Window w) {
    int b = 0;
    Tk_GetPixelsFromObj(NULL, w, *(Tcl_Obj **)(rec + opts[0]->objOffset), &b);
    return b;
}
static void boxSize(ClientData cd, char *rec, const Tk_OptionSpec **opts, Tk_Window w,
                    int width, int height, int inner, int *wPtr, int *hPtr) {
    int b = border(opts, rec, w);
    *wPtr = width + 2 * b;
    *hPtr = height + 2 * b;
}
static void boxBox(ClientData cd, char *rec, const Tk_OptionSpec **opts, Tk_Window w,
                   int x, int y, int width, int height, int inner,
                   int *xPtr, int *yPtr, int *wPtr, int *hPtr) {
    int b = inner ? border(opts, rec, w) : 0;
    *xPtr = x + b; *yPtr = y + b; *wPtr = width - 2 * b; *hPtr = height - 2 * b;
}
static int boxBorder(ClientData cd, char *rec, const Tk_OptionSpec **opts, Tk_Window w) {
    return border(opts, rec, w);
}
static void boxDraw(ClientData cd, char *rec, const Tk_OptionSpec **opts, Tk_Window w,
                    Drawable d, int x, int y, int width, int height, int state) {
    printf("draw %dx%d at %d,%d\n", width, height, x, y);
}
static Tk_ElementSpec boxSpec = {TK_STYLE_VERSION_1, "box", elemOpts, boxSize, boxBox, boxBorder, boxDraw};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Tk_StyleEngine engine = Tk_RegisterStyleEngine("flat", Tk_GetStyleEngine(NULL));
    printf("engine found: %d\n", Tk_GetStyleEngine("flat") == engine);
    int id = Tk_RegisterStyledElement(engine, &boxSpec);
    printf("element id: %d\n", id == Tk_GetElementId("box"));
    Tk_Style style = Tk_CreateStyle("plain", engine, NULL);
    printf("style name: %s\n", Tk_NameOfStyle(style));
    printf("get style: %d\n", Tk_GetStyle(it, "plain") == style);

    Tk_OptionTable table = Tk_CreateOptionTable(it, specs);
    Rec r = {NULL};
    Tk_InitOptions(it, (char *)&r, table, top);
    Tk_StyledElement el = Tk_GetStyledElement(style, id, table);
    int w, h, bx, by, bw, bh;
    Tk_GetElementSize(style, el, (char *)&r, top, 20, 10, 0, &w, &h);
    printf("size: %dx%d\n", w, h);
    Tk_GetElementBox(style, el, (char *)&r, top, 0, 0, 40, 30, 1, &bx, &by, &bw, &bh);
    printf("box: %dx%d at %d,%d\n", bw, bh, bx, by);
    printf("border width: %d\n", Tk_GetElementBorderWidth(style, el, (char *)&r, top));
    Tk_DrawElement(style, el, (char *)&r, top, 0, 5, 5, 30, 20, 0);

    Tcl_Obj *o = Tcl_NewStringObj("plain", -1);
    Tcl_IncrRefCount(o);
    Tk_Style s2 = Tk_AllocStyleFromObj(it, o);
    printf("from obj: %d %d\n", s2 == style, Tk_GetStyleFromObj(o) == style);
    Tk_FreeStyleFromObj(o);
    Tcl_DecrRefCount(o);
    Tk_FreeConfigOptions((char *)&r, table, top);
    Tk_FreeStyle(style);
    printf("bad: %s\n", Tk_GetStyle(it, "none") ? "style" : Tcl_GetStringResult(it));
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
engine found: 1
element id: 1
style name: plain
get style: 1
size: 26x16
box: 34x24 at 3,3
border width: 3
draw 30x20 at 5,5
from obj: 1 1
bad: style "none" doesn't exist
```

## `Tk_RegisterStyleEngine`

**Not in libztk yet.**

```c
Tk_StyleEngine Tk_RegisterStyleEngine(const char *name, Tk_StyleEngine parent);
```

Makes the style engine NAME, which takes each element it does not have from PARENT. A NULL NAME is the default engine.

**Memory.** The engine lives as long as the process.

**Errors.** NULL when an engine of NAME exists.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetStyleEngine`

**Not in libztk yet.**

```c
Tk_StyleEngine Tk_GetStyleEngine(const char *name);
```

Gives the engine NAME, or the default engine for a NULL NAME.

**Memory.** None.

**Errors.** NULL for an unknown name.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_RegisterStyledElement`

**Not in libztk yet.**

```c
int Tk_RegisterStyledElement(Tk_StyleEngine engine, Tk_ElementSpec *templatePtr);
```

Adds to ENGINE the element of TEMPLATEPTR: its name, the options it reads, and its procs of size, box, border width, and draw. It returns the id of the element.

**Memory.** Tk copies the spec.

**Errors.** -1 for a spec of a version that Tk does not know.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetElementId`

**Not in libztk yet.**

```c
int Tk_GetElementId(const char *name);
```

Gives the id of the element NAME. A name such as `Up.arrow` with no element of its own gives the id of the generic element `arrow`.

**Memory.** None.

**Errors.** -1 for an unknown name.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateStyle`

**Not in libztk yet.**

```c
Tk_Style Tk_CreateStyle(const char *name, Tk_StyleEngine engine, ClientData clientData);
```

Makes the style NAME on ENGINE, with CLIENTDATA for the procs of its elements.

**Memory.** `Tk_FreeStyle` frees it.

**Errors.** NULL when a style of NAME exists.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_NameOfStyle`

**Not in libztk yet.**

```c
const char *Tk_NameOfStyle(Tk_Style style);
```

Gives the name of STYLE.

**Memory.** The string belongs to STYLE.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetStyle`

**Not in libztk yet.**

```c
Tk_Style Tk_GetStyle(Tcl_Interp *interp, const char *name);
```

Gives the style NAME, or the default style for a NULL or empty NAME, and takes a reference.

**Memory.** `Tk_FreeStyle` drops the reference.

**Errors.** NULL, with a message in the result of INTERP, for an unknown name.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeStyle`

**Not in libztk yet.**

```c
void Tk_FreeStyle(Tk_Style style);
```

Drops a reference to STYLE. The style stays until its last reference.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_AllocStyleFromObj`

**Not in libztk yet.**

```c
Tk_Style Tk_AllocStyleFromObj(Tcl_Interp *interp, Tcl_Obj *objPtr);
```

Gives the style of the name in OBJPTR as `Tk_GetStyle` does, and keeps it in OBJPTR.

**Memory.** `Tk_FreeStyleFromObj` drops the reference.

**Errors.** NULL, with a message, for an unknown name.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetStyleFromObj`

**Not in libztk yet.**

```c
Tk_Style Tk_GetStyleFromObj(Tcl_Obj *objPtr);
```

Gives the style that `Tk_AllocStyleFromObj` kept in OBJPTR, with no new reference.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeStyleFromObj`

**Not in libztk yet.**

```c
void Tk_FreeStyleFromObj(Tcl_Obj *objPtr);
```

Drops the reference of `Tk_AllocStyleFromObj`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetStyledElement`

**Not in libztk yet.**

```c
Tk_StyledElement Tk_GetStyledElement(Tk_Style style, int elementId,
        Tk_OptionTable optionTable);
```

Gives the element ELEMENTID of STYLE for the widgets of OPTIONTABLE, with the options of the table that the element reads.

**Memory.** Tk keeps it with the style.

**Errors.** NULL when the engine of STYLE and its parents have no such element, or the table lacks one of its options.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetElementSize`

**Not in libztk yet.**

```c
void Tk_GetElementSize(Tk_Style style, Tk_StyledElement element, char *recordPtr, Tk_Window tkwin,
        int width, int height, int inner, int *widthPtr, int *heightPtr);
```

Gives the outer size of the element for a content of WIDTH by HEIGHT, from the getSize proc of the element.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetElementBox`

**Not in libztk yet.**

```c
void Tk_GetElementBox(Tk_Style style, Tk_StyledElement element, char *recordPtr, Tk_Window tkwin,
        int x, int y, int width, int height, int inner,
        int *xPtr, int *yPtr, int *widthPtr, int *heightPtr);
```

Gives the box of the element in the area X, Y, WIDTH, HEIGHT: the inner box for the content with INNER, else the outer box, from the getBox proc.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetElementBorderWidth`

**Not in libztk yet.**

```c
int Tk_GetElementBorderWidth(Tk_Style style, Tk_StyledElement element, char *recordPtr, Tk_Window tkwin);
```

Gives the border width of the element, from its getBorderWidth proc.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DrawElement`

**Not in libztk yet.**

```c
void Tk_DrawElement(Tk_Style style, Tk_StyledElement element, char *recordPtr, Tk_Window tkwin,
        Drawable d, int x, int y, int width, int height, int state);
```

Draws the element in D at X, Y, WIDTH, HEIGHT with the STATE flags TK_ELEMENT_STATE_ACTIVE, DISABLED, FOCUS, and PRESSED, with its draw proc.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
