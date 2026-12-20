# The Tk C API: window attributes

The functions that set the class, the X attributes, the visual, and the colormap of a window, and the name of the application for `send`. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <string.h>
#include <tk.h>

static void worldChanged(ClientData cd) {
}

static const Tk_ClassProcs procs = {sizeof(Tk_ClassProcs), worldChanged, NULL, NULL};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Tk_Window w = Tk_CreateWindowFromPath(it, top, ".w", NULL);
    Tk_SetClass(w, "Gauge");
    Tk_SetClassProcs(w, &procs, NULL);
    Tcl_Eval(it, "winfo class .w");
    printf("class: %s\n", Tcl_GetStringResult(it));
    printf("exists before: %d\n", Tk_WindowId(w) != None);
    Tk_MakeWindowExist(w);
    printf("exists after: %d\n", Tk_WindowId(w) != None);
    Tk_SetWindowBackground(w, 0x123456);
    Tk_SetWindowBorder(w, 0xabcdef);
    Tk_SetWindowBorderWidth(w, 3);
    printf("background: %06lx border: %06lx width: %d\n",
        Tk_Attributes(w)->background_pixel, Tk_Attributes(w)->border_pixel,
        Tk_Changes(w)->border_width);
    Tk_SetWindowBackgroundPixmap(w, None);
    Tk_SetWindowBorderPixmap(w, None);
    XSetWindowAttributes atts;
    atts.cursor = None;
    atts.override_redirect = False;
    Tk_ChangeWindowAttributes(w, CWCursor | CWOverrideRedirect, &atts);
    printf("override: %d\n", Tk_Attributes(w)->override_redirect);
    int depth;
    Colormap cmap;
    Visual *v = Tk_GetVisual(it, top, "default", &depth, &cmap);
    printf("visual: %d depth: %d\n", v == Tk_Visual(top), depth == Tk_Depth(top));
    Colormap c = Tk_GetColormap(it, top, ".");
    printf("colormap of .: %d\n", c == Tk_Colormap(top));
    Tk_PreserveColormap(Tk_Display(top), c);
    Tk_FreeColormap(Tk_Display(top), c);
    Tk_FreeColormap(Tk_Display(top), c);
    Tk_Window t = Tk_CreateWindowFromPath(it, top, ".t", "");
    printf("visual set: %d\n", Tk_SetWindowVisual(t, Tk_Visual(top), Tk_Depth(top), Tk_Colormap(top)));
    Tk_SetWindowColormap(t, Tk_Colormap(top));
    printf("display: %d\n", Tk_DisplayName(top) != NULL);
    const char *name = Tk_SetAppName(top, "gauges");
    Tcl_Eval(it, "winfo interps");
    printf("send name: %s, listed: %d\n", name, strstr(Tcl_GetStringResult(it), name) != NULL);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
class: Gauge
exists before: 0
exists after: 1
background: 123456 border: abcdef width: 3
override: 0
visual: 1 depth: 1
colormap of .: 1
visual set: 1
display: 1
send name: gauges, listed: 1
```

## `Tk_SetClass`

**Not in libztk yet.**

```c
void Tk_SetClass(Tk_Window tkwin, const char *className);
```

Sets the class of TKWIN, as `winfo class` gives it and as the option database and `bind` use it. A widget of C calls it right after it makes its window.

**Memory.** Tk keeps the name as a uid. The caller keeps nothing.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetClassProcs`

**Not in libztk yet.**

```c
void Tk_SetClassProcs(Tk_Window tkwin, const Tk_ClassProcs *procs,
        ClientData instanceData);
```

Gives TKWIN the procs of its class: `worldChangedProc`, which Tk calls when a font or a color of the system changes, `createProc`, which makes the X window, and `modalProc`. Set `size` to `sizeof(Tk_ClassProcs)`. A NULL field means the default.

**Memory.** The caller keeps PROCS and INSTANCEDATA valid while the window lives. A static table is the usual form.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_MakeWindowExist`

**Not in libztk yet.**

```c
void Tk_MakeWindowExist(Tk_Window tkwin);
```

Makes the X window of TKWIN now. Tk makes it only at the first map, so `Tk_WindowId` gives `None` before. A widget calls it when it needs the id, for a GC or a pixmap.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetWindowBackground`

**Not in libztk yet.**

```c
void Tk_SetWindowBackground(Tk_Window tkwin, unsigned long pixel);
```

Sets the background pixel of TKWIN, the color that the X server clears the window with. `Tk_Attributes(tkwin)->background_pixel` gives it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetWindowBackgroundPixmap`

**Not in libztk yet.**

```c
void Tk_SetWindowBackgroundPixmap(Tk_Window tkwin, Pixmap pixmap);
```

Sets the background pixmap of TKWIN. `None` means no pixmap, and `ParentRelative` means the background of the parent.

**Memory.** The caller keeps the pixmap; X copies it only when the window exists.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetWindowBorder`

**Not in libztk yet.**

```c
void Tk_SetWindowBorder(Tk_Window tkwin, unsigned long pixel);
```

Sets the pixel of the X border of TKWIN. Most widgets draw their own border and leave the X border at the width 0.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetWindowBorderPixmap`

**Not in libztk yet.**

```c
void Tk_SetWindowBorderPixmap(Tk_Window tkwin, Pixmap pixmap);
```

Sets a pixmap for the X border of TKWIN.

**Memory.** The caller keeps the pixmap.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetWindowBorderWidth`

**Not in libztk yet.**

```c
void Tk_SetWindowBorderWidth(Tk_Window tkwin, int width);
```

Sets the width of the X border of TKWIN. `Tk_Changes(tkwin)->border_width` gives it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_ChangeWindowAttributes`

**Not in libztk yet.**

```c
void Tk_ChangeWindowAttributes(Tk_Window tkwin, unsigned long valueMask,
        XSetWindowAttributes *attsPtr);
```

Sets the fields of ATTSPTR that VALUEMASK names, such as `CWCursor` and `CWOverrideRedirect`, as `XChangeWindowAttributes` does. Tk keeps them in `Tk_Attributes` when the window does not exist yet, and sends them when it does.

**Memory.** Tk copies the fields. The caller keeps the struct.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetVisual`

**Not in libztk yet.**

```c
Visual *Tk_GetVisual(Tcl_Interp *interp, Tk_Window tkwin, const char *string,
        int *depthPtr, Colormap *colormapPtr);
```

Gives the visual that STRING names on the screen of TKWIN, in the forms of the option `-visual`: `default`, a class with a depth such as `truecolor 24`, `best`, a window path, or a visual id. It stores the depth in DEPTHPTR, and in COLORMAPPTR the default colormap when the visual is the default one, else `None`. COLORMAPPTR may be NULL.

**Memory.** Tk owns the visual.

**Errors.** NULL with a message in INTERP when STRING names no visual of the screen.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetColormap`

**Not in libztk yet.**

```c
Colormap Tk_GetColormap(Tcl_Interp *interp, Tk_Window tkwin, const char *string);
```

Gives a colormap for TKWIN: a new one for `new`, or the colormap of the window that STRING names, as the option `-colormap` does.

**Memory.** Each call holds a reference. Free it with `Tk_FreeColormap`.

**Errors.** `None` with a message in INTERP when STRING names no window, or one on another screen.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PreserveColormap`

**Not in libztk yet.**

```c
void Tk_PreserveColormap(Display *display, Colormap colormap);
```

Adds a reference to a colormap of `Tk_GetColormap`, so that it lives until the matching `Tk_FreeColormap`.

**Memory.** Call `Tk_FreeColormap` once for each call.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeColormap`

**Not in libztk yet.**

```c
void Tk_FreeColormap(Display *display, Colormap colormap);
```

Drops a reference to COLORMAP. Tk frees a colormap that it made at the last reference, and never frees a default colormap.

**Memory.** Each `Tk_GetColormap` and `Tk_PreserveColormap` needs one call.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetWindowVisual`

**Not in libztk yet.**

```c
int Tk_SetWindowVisual(Tk_Window tkwin, Visual *visual, int depth,
        Colormap colormap);
```

Sets the visual, the depth, and the colormap of TKWIN before its X window exists. It gives 1, or 0 when the window exists already and nothing changes.

**Memory.** None.

**Errors.** 0 when the X window exists.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetWindowColormap`

**Not in libztk yet.**

```c
void Tk_SetWindowColormap(Tk_Window tkwin, Colormap colormap);
```

Sets the colormap of TKWIN, and adds the window to `WM_COLORMAP_WINDOWS` of its toplevel when the colormap is not that of the toplevel.

**Memory.** The caller keeps the colormap valid while the window uses it.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DisplayName`

**Not in libztk yet.**

```c
const char *Tk_DisplayName(Tk_Window tkwin);
```

Gives the name of the display of TKWIN, such as `:0`, as `winfo screen` uses it.

**Memory.** Tk owns the string.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetAppName`

**Not in libztk yet.**

```c
const char *Tk_SetAppName(Tk_Window tkwin, const char *name);
```

Registers the application of TKWIN for `send` with NAME. When another application of the display has the name, Tk adds ` #2`, ` #3`, and so on. It gives the name that it registered, which `winfo interps` lists.

**Memory.** Tk owns the returned string.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
