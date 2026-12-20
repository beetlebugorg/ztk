# The Tk C API: geometry managers and window maps

The functions that a geometry manager of C uses: the manager of a window, the map and the unmap, the move and the resize, the internal border, and a place in a window other than the parent. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <string.h>
#include <tk.h>

static void reqProc(ClientData cd, Tk_Window child) {
    printf("request: %s %dx%d\n", Tk_PathName(child), Tk_ReqWidth(child), Tk_ReqHeight(child));
}

static void lostProc(ClientData cd, Tk_Window child) {
    printf("lost slave: %s\n", Tk_PathName(child));
}

static Tk_GeomMgr mgr = {"corner", reqProc, lostProc};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Tcl_Eval(it, "wm geometry . 200x150+0+0; frame .f -width 40 -height 30; frame .g; frame .g.h");
    Tk_Window f = Tk_NameToWindow(it, ".f", top);
    Tk_Window g = Tk_NameToWindow(it, ".g", top);
    Tk_Window h = Tk_NameToWindow(it, ".g.h", top);
    Tk_ManageGeometry(f, &mgr, NULL);
    Tcl_Eval(it, "winfo manager .f");
    printf("manager: %s\n", Tcl_GetStringResult(it));
    Tk_GeometryRequest(f, 50, 20);
    Tk_MoveResizeWindow(f, 10, 20, 50, 20);
    Tk_MapWindow(f);
    Tcl_Eval(it, "update");
    Tcl_Eval(it, "list [winfo ismapped .f] [winfo x .f] [winfo y .f] [winfo width .f]");
    printf("placed: %s\n", Tcl_GetStringResult(it));
    Tk_MoveWindow(f, 30, 40);
    Tk_ResizeWindow(f, 60, 25);
    printf("moved: %d %d %d %d\n", Tk_X(f), Tk_Y(f), Tk_Width(f), Tk_Height(f));
    Tk_SetInternalBorder(g, 4);
    printf("border: %d\n", Tk_InternalBorderLeft(g));
    Tk_SetInternalBorderEx(g, 1, 2, 3, 4);
    printf("sides: %d %d %d %d\n", Tk_InternalBorderLeft(g), Tk_InternalBorderRight(g),
        Tk_InternalBorderTop(g), Tk_InternalBorderBottom(g));
    Tk_SetMinimumRequestSize(g, 70, 35);
    printf("minimum: %d %d\n", Tk_MinReqWidth(g), Tk_MinReqHeight(g));
    Tcl_Eval(it, "place .g -x 100 -y 50 -width 80 -height 60; update");
    Tk_MaintainGeometry(h, g, 5, 6, 20, 10);
    Tcl_Eval(it, "update");
    printf("maintained: %d %d\n", Tk_X(h), Tk_Y(h));
    int rx, ry;
    Tk_GetRootCoords(h, &rx, &ry);
    char cmd[100];
    snprintf(cmd, sizeof cmd, "expr {[winfo rootx .g.h] == %d && [winfo rooty .g.h] == %d}", rx, ry);
    Tcl_Eval(it, cmd);
    printf("root coords match winfo: %s\n", Tcl_GetStringResult(it));
    Tk_UnmaintainGeometry(h, g);
    Tk_UnmapWindow(f);
    Tcl_Eval(it, "winfo ismapped .f");
    printf("after unmap: %s\n", Tcl_GetStringResult(it));
    Tk_ManageGeometry(f, NULL, NULL);
    Tcl_Eval(it, "pack .f; winfo manager .f");
    printf("now: %s\n", Tcl_GetStringResult(it));
    Tk_DestroyWindow(f);
    printf("exists: %d\n", Tk_NameToWindow(it, ".f", top) != NULL);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
manager: corner
request: .f 50x20
placed: 1 10 20 50
moved: 30 40 60 25
border: 4
sides: 1 2 3 4
minimum: 70 35
maintained: 5 6
root coords match winfo: 1
after unmap: 0
now: pack
exists: 0
```

## `Tk_ManageGeometry`

**Not in libztk yet.**

```c
void Tk_ManageGeometry(Tk_Window tkwin, const Tk_GeomMgr *mgrPtr,
        ClientData clientData);
```

Makes the manager MGRPTR the geometry manager of TKWIN. Tk calls its `requestProc` when TKWIN asks for a new size with `Tk_GeometryRequest`, and its `lostSlaveProc` when another manager takes TKWIN. The `name` field is what `winfo manager` gives. A NULL MGRPTR removes the manager with no call.

**Memory.** The caller keeps MGRPTR and CLIENTDATA valid while the manager is set. A static `Tk_GeomMgr` is the usual form.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_MapWindow`

**Not in libztk yet.**

```c
void Tk_MapWindow(Tk_Window tkwin);
```

Maps TKWIN, and makes its X window first when it has none. A geometry manager calls it after it gives the window its place. The window shows only when its parent is mapped too.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_UnmapWindow`

**Not in libztk yet.**

```c
void Tk_UnmapWindow(Tk_Window tkwin);
```

Unmaps TKWIN, as a manager does when the window does not fit or the manager forgets it. `winfo ismapped` then gives 0.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_MoveWindow`

**Not in libztk yet.**

```c
void Tk_MoveWindow(Tk_Window tkwin, int x, int y);
```

Moves TKWIN to X and Y in its parent. `Tk_X` and `Tk_Y` give the new place at once; the X server gets it at the next flush.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_ResizeWindow`

**Not in libztk yet.**

```c
void Tk_ResizeWindow(Tk_Window tkwin, int width, int height);
```

Gives TKWIN the size WIDTH and HEIGHT. This sets the real size, not the requested size: use `Tk_GeometryRequest` for a request.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_MoveResizeWindow`

**Not in libztk yet.**

```c
void Tk_MoveResizeWindow(Tk_Window tkwin, int x, int y, int width, int height);
```

Does `Tk_MoveWindow` and `Tk_ResizeWindow` in one call.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetInternalBorder`

**Not in libztk yet.**

```c
void Tk_SetInternalBorder(Tk_Window tkwin, int width);
```

Sets the internal border of TKWIN to WIDTH on each side. A manager, such as `pack` in a frame, keeps its slaves inside it. `Tk_InternalBorderLeft` and the other macros give it. `Tk_SetInternalBorderEx` sets each side on its own.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetInternalBorderEx`

**Not in libztk yet.**

```c
void Tk_SetInternalBorderEx(Tk_Window tkwin, int left, int right,
        int top, int bottom);
```

Sets the internal border of TKWIN with a width for each side.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetMinimumRequestSize`

**Not in libztk yet.**

```c
void Tk_SetMinimumRequestSize(Tk_Window tkwin, int minWidth, int minHeight);
```

Sets the smallest size that a geometry manager of the slaves of TKWIN asks for it, as a frame does with its options `-width` and `-height` when propagation is on.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_MaintainGeometry`

**Not in libztk yet.**

```c
void Tk_MaintainGeometry(Tk_Window window, Tk_Window container,
        int x, int y, int width, int height);
```

Places WINDOW at X and Y in CONTAINER, which need not be its parent, and keeps it there when CONTAINER or one of its ancestors moves, maps, or unmaps. `place -in` and `pack -in` use it. When CONTAINER is the parent, it is a move and a resize.

**Memory.** Tk keeps a record of the pair until `Tk_UnmaintainGeometry` or the destroy of one of the windows.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_UnmaintainGeometry`

**Not in libztk yet.**

```c
void Tk_UnmaintainGeometry(Tk_Window window, Tk_Window container);
```

Ends the work of `Tk_MaintainGeometry` for the pair, and unmaps WINDOW when CONTAINER is not its parent.

**Memory.** Tk frees the record of the pair.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetRootCoords`

**Not in libztk yet.**

```c
void Tk_GetRootCoords(Tk_Window tkwin, int *xPtr, int *yPtr);
```

Stores the place of the top left corner of TKWIN on the screen, as `winfo rootx` and `winfo rooty` give it.

**Memory.** The caller owns the two ints.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DestroyWindow`

**Not in libztk yet.**

```c
void Tk_DestroyWindow(Tk_Window tkwin);
```

Destroys TKWIN and its descendants, as `destroy` does. The `<Destroy>` bindings and the event handlers run, and its name no longer resolves.

**Memory.** Tk frees the window. Do not use TKWIN after the call.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
