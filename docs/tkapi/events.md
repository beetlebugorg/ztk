# The Tk C API: events

The functions that run bindings, send and queue events, and filter them, with the rest of the functions of the binding tables and the handlers of [Bindings](bind.md). libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <string.h>
#include <tk.h>

static int generic(ClientData cd, XEvent *ev) {
    if (ev->type == KeyPress) printf("generic handler saw a key\n");
    return 0;
}
static int client(Tk_Window w, XEvent *ev) { return 0; }
static Tk_RestrictAction hold(ClientData cd, XEvent *ev) {
    return ev->type == KeyPress ? TK_DEFER_EVENT : TK_PROCESS_EVENT;
}

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Tcl_Eval(it, "update");
    Tk_BindingTable table = Tk_CreateBindingTable(it);
    ClientData tag = (ClientData)Tk_GetUid("Gauge");
    Tk_CreateBinding(it, table, tag, "<KeyPress>", "puts {bound key}", 0);
    Tk_CreateBinding(it, table, tag, "<Button-1>", "puts click", 0);
    Tk_GetAllBindings(it, table, tag);
    printf("bindings: %s\n", Tcl_GetStringResult(it));

    XEvent ev;
    memset(&ev, 0, sizeof ev);
    ev.xkey.type = KeyPress;
    ev.xkey.serial = NextRequest(Tk_Display(top));
    ev.xkey.display = Tk_Display(top);
    ev.xkey.window = Tk_WindowId(top);
    ev.xkey.root = RootWindowOfScreen(Tk_Screen(top));
    ev.xkey.keycode = 38;
    ev.xkey.same_screen = True;
    fflush(stdout);
    Tk_BindEvent(table, &ev, top, 1, &tag);

    Tk_DeleteAllBindings(table, tag);
    Tcl_ResetResult(it);
    Tk_GetAllBindings(it, table, tag);
    printf("after delete: {%s}\n", Tcl_GetStringResult(it));
    Tk_DeleteBindingTable(table);

    Tk_CreateGenericHandler(generic, NULL);
    Tk_HandleEvent(&ev);
    Tk_DeleteGenericHandler(generic, NULL);
    Tk_HandleEvent(&ev);
    printf("handler deleted\n");

    ClientData old;
    Tk_RestrictProc *prev = Tk_RestrictEvents(hold, NULL, &old);
    Tk_QueueWindowEvent(&ev, TCL_QUEUE_TAIL);
    Tcl_DoOneEvent(TCL_DONT_WAIT | TCL_WINDOW_EVENTS);
    Tk_RestrictEvents(prev, old, &old);
    printf("restrict: %s\n", prev == NULL ? "no earlier proc" : "earlier proc");

    printf("collapse was %d\n", Tk_CollapseMotionEvents(Tk_Display(top), 0));
    Tk_CollapseMotionEvents(Tk_Display(top), 1);
    Tk_CreateClientMessageHandler(client);
    Tk_DeleteClientMessageHandler(client);
    printf("client handler added and deleted\n");
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
bindings: <Button-1> <Key>
bound key
after delete: {}
generic handler saw a key
handler deleted
restrict: no earlier proc
collapse was 0
client handler added and deleted
```

## `Tk_BindEvent`

**Not in libztk yet.**

```c
void Tk_BindEvent(Tk_BindingTable bindingTable, XEvent *eventPtr,
        Tk_Window tkwin, int numObjects, ClientData *objectPtr);
```

Runs the script of the best binding of EVENTPTR in BINDINGTABLE for each of the NUMOBJECTS tags of OBJECTPTR, in order, as Tk does for the bind tags of a window. A `break` in a script stops the rest.

**Memory.** The caller owns EVENTPTR.

**Errors.** An error of a script goes to `bgerror`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetAllBindings`

**Not in libztk yet.**

```c
void Tk_GetAllBindings(Tcl_Interp *interp, Tk_BindingTable bindingTable,
        ClientData object);
```

Appends to the result of INTERP the event sequence of each binding of OBJECT in BINDINGTABLE, as `bind TAG` gives. With no binding, it leaves the result as it is.

**Memory.** The result belongs to INTERP.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DeleteAllBindings`

**Not in libztk yet.**

```c
void Tk_DeleteAllBindings(Tk_BindingTable bindingTable, ClientData object);
```

Deletes each binding of OBJECT in BINDINGTABLE. Tk calls it for a window when the window is destroyed.

**Memory.** Frees the scripts.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_HandleEvent`

**Not in libztk yet.**

```c
void Tk_HandleEvent(XEvent *eventPtr);
```

Sends EVENTPTR now to the generic handlers and then to the event handlers of its window, with no queue.

**Memory.** The caller owns EVENTPTR.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_QueueWindowEvent`

**Not in libztk yet.**

```c
void Tk_QueueWindowEvent(XEvent *eventPtr, Tcl_QueuePosition position);
```

Copies EVENTPTR into the Tcl event queue at POSITION, TCL_QUEUE_TAIL, TCL_QUEUE_HEAD, or TCL_QUEUE_MARK. A later motion event can take the place of a queued one, as `Tk_CollapseMotionEvents` sets.

**Memory.** Tk copies the event.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_RestrictEvents`

**Not in libztk yet.**

```c
Tk_RestrictProc *Tk_RestrictEvents(Tk_RestrictProc *proc, ClientData arg,
        ClientData *prevArgPtr);
```

Sets PROC as the filter of window events, which gives TK_PROCESS_EVENT, TK_DEFER_EVENT, or TK_DISCARD_EVENT for each event. A deferred event stays in the queue. It returns the earlier filter, and its argument in *PREVARGPTR, so a caller can put it back. NULL removes the filter.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CollapseMotionEvents`

**Not in libztk yet.**

```c
int Tk_CollapseMotionEvents(Display *display, int collapse);
```

Sets whether a queued motion event of DISPLAY takes the place of the one before it, and returns the old setting.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DeleteGenericHandler`

**Not in libztk yet.**

```c
void Tk_DeleteGenericHandler(Tk_GenericProc *proc, ClientData clientData);
```

Deletes the generic handler that `Tk_CreateGenericHandler` added with the same PROC and CLIENTDATA.

**Memory.** None.

**Errors.** None for a handler that does not exist.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateClientMessageHandler`

**Not in libztk yet.**

```c
void Tk_CreateClientMessageHandler(Tk_ClientMessageProc *proc);
```

Adds PROC, which Tk calls with each ClientMessage event that no window protocol takes. A return other than 0 stops the call of the next handler.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DeleteClientMessageHandler`

**Not in libztk yet.**

```c
void Tk_DeleteClientMessageHandler(Tk_ClientMessageProc *proc);
```

Deletes the handler PROC.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
