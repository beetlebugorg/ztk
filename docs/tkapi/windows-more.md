# The Tk C API: more window functions

The functions that make, find, stack, and move windows, the grid of a toplevel, the X error handlers, and the state of the user and the pointer. They follow [Windows and events](windows.md). libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

static int handled;
static int onError(ClientData cd, XErrorEvent *e) { handled++; return 0; }

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Display *d = Tk_Display(top);
    Tk_Window a = Tk_CreateWindowFromPath(it, top, ".a", NULL);
    Tk_Window b = Tk_CreateWindowFromPath(it, top, ".b", NULL);
    Tk_Window anon = Tk_CreateAnonymousWindow(it, top, NULL);
    printf("anonymous name: %s\n", Tk_PathName(anon) ? Tk_PathName(anon) : "NULL");
    printf("interp same: %d\n", Tk_Interp(a) == it);
    XWindowChanges ch = {.x = 10, .y = 20, .width = 80, .height = 40};
    Tk_ConfigureWindow(a, CWX | CWY | CWWidth | CWHeight, &ch);
    Tk_GeometryRequest(top, 200, 100);
    Tk_MapWindow(a);
    Tk_MapWindow(b);
    Tk_MapWindow(top);
    Tcl_Eval(it, "update");
    printf("a: %dx%d+%d+%d\n", Tk_Width(a), Tk_Height(a), Tk_X(a), Tk_Y(a));
    printf("id to window: %d\n", Tk_IdToWindow(d, Tk_WindowId(a)) == a);
    Tk_RestackWindow(a, Above, b);
    Tcl_Eval(it, "winfo children .");
    printf("after restack: %s\n", Tcl_GetStringResult(it));
    Tk_MoveToplevelWindow(top, 30, 40);
    Tcl_Eval(it, "update; wm geometry .");
    printf("moved: %s\n", Tcl_GetStringResult(it));
    int rx, ry, rw, rh;
    Tk_GetVRootGeometry(top, &rx, &ry, &rw, &rh);
    printf("vroot origin: %d,%d\n", rx, ry);
    int ox, oy;
    Tk_GetRootCoords(a, &ox, &oy);
    printf("coords to window: %d\n", Tk_CoordsToWindow(ox + 5, oy + 5, top) == a);
    Tk_SetGrid(top, 10, 5, 20, 20);
    Tcl_Eval(it, "wm grid .");
    printf("grid: %s\n", Tcl_GetStringResult(it));
    Tk_UnsetGrid(top);
    Tcl_Eval(it, "wm grid .");
    printf("unset: {%s}\n", Tcl_GetStringResult(it));
    Tk_ErrorHandler h = Tk_CreateErrorHandler(d, -1, -1, -1, onError, NULL);
    Tk_DeleteErrorHandler(h);
    printf("error handler added and deleted, calls: %d\n", handled);
    Tk_SetCaretPos(a, 4, 2, 12);
    Tk_SetTSOrigin(a, Tk_GetGC(a, 0, NULL), 0, 0);
    Tk_UpdatePointer(top, 0, 0, 0);
    printf("strict motif: %d\n", Tk_StrictMotif(top));
    printf("inactive time known: %d\n", Tk_GetUserInactiveTime(d) >= -1);
    Tk_ResetUserInactiveTime(d);
#if TK_MAJOR_VERSION < 9
    Tk_FreeXId(d, 0); /* Tk 9 removed it */
#endif
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
anonymous name: NULL
interp same: 1
a: 80x40+10+20
id to window: 1
after restack: .b .a
moved: 200x100+30+40
vroot origin: 0,0
coords to window: 1
grid: 10 5 20 20
unset: {}
error handler added and deleted, calls: 0
strict motif: 0
inactive time known: 1
```

## `Tk_CreateWindowFromPath`

**Not in libztk yet.**

```c
Tk_Window Tk_CreateWindowFromPath(Tcl_Interp *interp, Tk_Window tkwin,
        const char *pathName, const char *screenName);
```

Creates the window PATHNAME in the application of TKWIN. Its parent must exist. With a NULL SCREENNAME, it is an internal window; with a SCREENNAME, an empty one included, it is a toplevel on that screen. The X window comes at the first map or `Tk_MakeWindowExist`.

**Memory.** `Tk_DestroyWindow` frees it.

**Errors.** NULL, with a message in the result of INTERP, for a bad path or a name in use.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateAnonymousWindow`

**Not in libztk yet.**

```c
Tk_Window Tk_CreateAnonymousWindow(Tcl_Interp *interp, Tk_Window parent,
        const char *screenName);
```

Creates a child of PARENT with no path name, as for a part of a widget. `Tk_PathName` gives NULL for it, and no command finds it.

**Memory.** `Tk_DestroyWindow` frees it.

**Errors.** NULL, with a message, for a bad screen.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Interp`

**Not in libztk yet.**

```c
Tcl_Interp *Tk_Interp(Tk_Window tkwin);
```

Gives the interpreter of the application of TKWIN.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_ConfigureWindow`

**Not in libztk yet.**

```c
void Tk_ConfigureWindow(Tk_Window tkwin, unsigned int valueMask,
        XWindowChanges *valuePtr);
```

Sets the fields of VALUEPTR that VALUEMASK names, CWX, CWY, CWWidth, CWHeight, CWBorderWidth, CWSibling, and CWStackMode, in the record of TKWIN and in its X window. A geometry manager calls `Tk_MoveResizeWindow` in place of it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_IdToWindow`

**Not in libztk yet.**

```c
Tk_Window Tk_IdToWindow(Display *display, Window window);
```

Gives the Tk window of the X window WINDOW on DISPLAY, or NULL.

**Memory.** None.

**Errors.** NULL for an X window that Tk does not know.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_RestackWindow`

**Not in libztk yet.**

```c
int Tk_RestackWindow(Tk_Window tkwin, int aboveBelow, Tk_Window other);
```

Puts TKWIN `Above` or `Below` its sibling OTHER, or at the top or the bottom with a NULL OTHER, as `raise` and `lower` do. It returns TCL_OK or TCL_ERROR.

**Memory.** None.

**Errors.** TCL_ERROR when OTHER is not a sibling.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_MoveToplevelWindow`

**Not in libztk yet.**

```c
void Tk_MoveToplevelWindow(Tk_Window tkwin, int x, int y);
```

Moves the toplevel TKWIN to the screen place X, Y, as `wm geometry +X+Y` does.

**Memory.** None.

**Errors.** It panics for a window that is not a toplevel.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetVRootGeometry`

**Not in libztk yet.**

```c
void Tk_GetVRootGeometry(Tk_Window tkwin, int *xPtr, int *yPtr,
        int *widthPtr, int *heightPtr);
```

Gives the place and the size of the virtual root of the toplevel of TKWIN, as `winfo vrootx` and the others give. With no virtual root, it is the screen at 0, 0.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CoordsToWindow`

**Not in libztk yet.**

```c
Tk_Window Tk_CoordsToWindow(int rootX, int rootY, Tk_Window tkwin);
```

Gives the deepest window of the application of TKWIN at the screen place ROOTX, ROOTY, as `winfo containing` does, or NULL.

**Memory.** None.

**Errors.** NULL when no window of the application is there.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetGrid`

**Not in libztk yet.**

```c
void Tk_SetGrid(Tk_Window tkwin, int reqWidth, int reqHeight,
        int widthInc, int heightInc);
```

Turns on gridded geometry for the toplevel of TKWIN: REQWIDTH and REQHEIGHT grid units at the requested size, and cells of WIDTHINC by HEIGHTINC pixels, as `wm grid` gives. A widget with `-setgrid` calls it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_UnsetGrid`

**Not in libztk yet.**

```c
void Tk_UnsetGrid(Tk_Window tkwin);
```

Turns off the grid that TKWIN set.

**Memory.** None.

**Errors.** None when TKWIN set no grid.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateErrorHandler`

**Not in libztk yet.**

```c
Tk_ErrorHandler Tk_CreateErrorHandler(Display *display, int error,
        int request, int minorCode, Tk_ErrorProc *errorProc, ClientData clientData);
```

Adds ERRORPROC for the X errors of DISPLAY that match ERROR, REQUEST, and MINORCODE, with -1 for any, from the requests after this call. A NULL ERRORPROC ignores them.

**Memory.** `Tk_DeleteErrorHandler` frees it.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DeleteErrorHandler`

**Not in libztk yet.**

```c
void Tk_DeleteErrorHandler(Tk_ErrorHandler handler);
```

Stops HANDLER for the requests after this call. It stays for the errors of earlier requests that come later.

**Memory.** Tk frees it when no such error can come.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetCaretPos`

**Not in libztk yet.**

```c
void Tk_SetCaretPos(Tk_Window tkwin, int x, int y, int height);
```

Tells the input method and the screen reader the place of the insert cursor in TKWIN, as `tk caret` does.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetTSOrigin`

**Not in libztk yet.**

```c
void Tk_SetTSOrigin(Tk_Window tkwin, GC gc, int x, int y);
```

Sets the tile and stipple origin of GC so that the pattern is at X, Y of the toplevel of TKWIN, for a pattern that lines up across windows.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_UpdatePointer`

**Not in libztk yet.**

```c
void Tk_UpdatePointer(Tk_Window tkwin, int x, int y, int state);
```

Tells Tk that the pointer is in TKWIN at the screen place X, Y with the button and modifier STATE, and makes the Enter, Leave, and button events of the change. The backends of Windows and macOS call it.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_StrictMotif`

**Not in libztk yet.**

```c
int Tk_StrictMotif(Tk_Window tkwin);
```

Gives the value of `tk_strictMotif` for the application of TKWIN.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetUserInactiveTime`

**Not in libztk yet.**

```c
long Tk_GetUserInactiveTime(Display *dpy);
```

Gives the milliseconds since the last input of the user, as `tk inactive` does, or -1 when the system cannot tell.

**Memory.** None.

**Errors.** -1 when unknown.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_ResetUserInactiveTime`

**Not in libztk yet.**

```c
void Tk_ResetUserInactiveTime(Display *dpy);
```

Sets the inactive time to 0, as `tk inactive reset` does.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeXId`

**Not in libztk yet.**

```c
void Tk_FreeXId(Display *display, XID xid);
```

Gives back an X resource id. Tk 8.6 and later keep no list, so it does nothing.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6 only. Tk 9.0 removed it.
