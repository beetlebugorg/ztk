# The Tk C API: windows and events

The functions that find a window, read its names and its size, ask its geometry manager for a size, and take its X events. libztk does not have them yet, so each example runs only on Tk, as [the index](README.md) tells.

## `Tk_NameToWindow`

**Not in libztk yet.**

```c
Tk_Window Tk_NameToWindow(Tcl_Interp *interp, const char *pathName,
        Tk_Window tkwin);
```

Gives the window PATHNAME of the application of TKWIN, or NULL when it does not exist.

**Memory.** Tk owns the window.

**Errors.** NULL, with a message in the result of INTERP.

**Versions.** Tk 8.6, 9.0, and 9.1.

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tcl_Eval(it, "frame .f; frame .f.g");
    Tk_Window w = Tk_NameToWindow(it, ".f.g", Tk_MainWindow(it));
    printf("%s %s %s\n", Tk_PathName(w), Tk_Name(w), Tk_PathName(Tk_Parent(w)));
    printf("%s\n", Tk_NameToWindow(it, ".nope", Tk_MainWindow(it)) == NULL ? Tcl_GetStringResult(it) : "?");
    Tk_DestroyWindow(w);
    Tcl_Eval(it, "winfo exists .f.g");
    printf("after Tk_DestroyWindow: %s\n", Tcl_GetStringResult(it));
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
.f.g g .f
bad window path name ".nope"
after Tk_DestroyWindow: 0
```

## `Tk_PathName, Tk_Name, Tk_Parent`

**Not in libztk yet.**

```c
const char *Tk_PathName(Tk_Window tkwin);
Tk_Uid Tk_Name(Tk_Window tkwin);
Tk_Window Tk_Parent(Tk_Window tkwin);
```

Give the path of a window, its last name, and its parent: NULL for a toplevel. They are macros that read the record of the window. The example of `Tk_NameToWindow` shows them.

**Memory.** Tk owns the strings. They are valid while the window exists.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DestroyWindow`

**Not in libztk yet.**

```c
void Tk_DestroyWindow(Tk_Window tkwin);
```

Destroys a window and its children, as `destroy` does. The example of `Tk_NameToWindow` shows it.

**Memory.** Tk frees the window. The handle is not valid after the call.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GeometryRequest`

**Not in libztk yet.**

```c
void Tk_GeometryRequest(Tk_Window tkwin, int reqWidth, int reqHeight);
```

Asks the geometry manager of a window for a size, as a widget does when its contents change. `Tk_ReqWidth` and `Tk_ReqHeight` give the size of the request, and `Tk_Width`, `Tk_Height`, and `Tk_IsMapped` give the size and the state that the window has after the geometry manager runs. These five are macros that read the record of the window.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window w = Tk_CreateWindow(it, Tk_MainWindow(it), "box", NULL);
    Tk_GeometryRequest(w, 120, 40);
    printf("req: %dx%d\n", Tk_ReqWidth(w), Tk_ReqHeight(w));
    Tcl_Eval(it, "pack .box; update; list [winfo width .box] [winfo height .box] [winfo ismapped .box]");
    printf("packed: %s\n", Tcl_GetStringResult(it));
    printf("size: %dx%d mapped %d\n", Tk_Width(w), Tk_Height(w), Tk_IsMapped(w) != 0);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
req: 120x40
packed: 120 40 1
size: 120x40 mapped 1
```

## `Tk_CreateEventHandler`

**Not in libztk yet.**

```c
void Tk_CreateEventHandler(Tk_Window tkwin, unsigned long mask,
        Tk_EventProc *proc, ClientData clientData);
```

Calls PROC with CLIENTDATA for each X event of TKWIN that MASK selects, such as `StructureNotifyMask` for the events Configure, Map, Unmap, and Destroy. A handler runs before the bindings of the window.

**Memory.** The caller owns CLIENTDATA. Tk drops the handler when the window is destroyed, after the Destroy event.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

static void onEvent(ClientData data, XEvent *ev) {
    const char *names[] = {[ConfigureNotify] = "Configure", [MapNotify] = "Map", [DestroyNotify] = "Destroy"};
    printf("%s %s\n", (const char *)data, names[ev->type]);
}

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tcl_Eval(it, "frame .f -width 50 -height 20");
    Tk_Window w = Tk_NameToWindow(it, ".f", Tk_MainWindow(it));
    Tk_CreateEventHandler(w, StructureNotifyMask, onEvent, ".f:");
    Tcl_Eval(it, "pack .f; update");
    Tk_DeleteEventHandler(w, StructureNotifyMask, onEvent, ".f:");
    Tcl_Eval(it, ".f configure -width 80; update");
    printf("deleted\n");
    Tk_CreateEventHandler(w, StructureNotifyMask, onEvent, ".f:");
    Tcl_Eval(it, "destroy .f");
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
.f: Configure
.f: Map
deleted
.f: Destroy
```

## `Tk_DeleteEventHandler`

**Not in libztk yet.**

```c
void Tk_DeleteEventHandler(Tk_Window tkwin, unsigned long mask,
        Tk_EventProc *proc, ClientData clientData);
```

Removes the handler with the same MASK, PROC, and CLIENTDATA. The example of `Tk_CreateEventHandler` shows that the handler sees no event after it.

**Memory.** None.

**Errors.** None. A handler that does not exist is not an error.

**Versions.** Tk 8.6, 9.0, and 9.1.
