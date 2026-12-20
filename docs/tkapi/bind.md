# The Tk C API: bindings and generic handlers

The functions of a table of bindings, as the command `bind` keeps them, and the handlers that see each X event of the application. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

static int handled = 0;

static int generic(ClientData data, XEvent *ev) {
    if (ev->type == ConfigureNotify) handled++;
    return 0;
}

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_BindingTable table = Tk_CreateBindingTable(it);
    Tk_CreateBinding(it, table, (ClientData)Tk_GetUid("box"), "<Key-a>", "puts {a on box}", 0);
    Tk_CreateBinding(it, table, (ClientData)Tk_GetUid("box"), "<Key-a>", "puts {and more}", 1);
    printf("script: %s\n", Tk_GetBinding(it, table, (ClientData)Tk_GetUid("box"), "<Key-a>"));
    Tk_DeleteBinding(it, table, (ClientData)Tk_GetUid("box"), "<Key-a>");
    printf("after delete: %s\n", Tk_GetBinding(it, table, (ClientData)Tk_GetUid("box"), "<Key-a>") == NULL ? "NULL" : "?");
    Tk_DeleteBindingTable(table);
    Tk_CreateGenericHandler(generic, NULL);
    Tcl_Eval(it, "wm geometry . 100x50; update; wm geometry . 120x60; update");
    printf("generic handler saw Configure: %d\n", handled > 0);
    Tk_DeleteGenericHandler(generic, NULL);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
script: puts {a on box}
puts {and more}
after delete: NULL
generic handler saw Configure: 1
```

## `Tk_CreateBindingTable`

**Not in libztk yet.**

```c
Tk_BindingTable Tk_CreateBindingTable(Tcl_Interp *interp);
```

Makes an empty table of bindings. Its scripts run in INTERP. The command `bind` uses the table of the application, and a widget of C, such as the canvas for its items, makes its own.

**Memory.** `Tk_DeleteBindingTable` frees the table and its scripts.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateBinding`

**Not in libztk yet.**

```c
unsigned long Tk_CreateBinding(Tcl_Interp *interp, Tk_BindingTable bindingTable,
        ClientData object, const char *eventStr, const char *script, int append);
```

Binds SCRIPT to the event pattern EVENTSTR of OBJECT, a tag of the table: a `Tk_Uid` for a name. With APPEND 1, the script goes after the script that the binding has, on a new line. Gives the event mask of the pattern.

**Memory.** Tk copies the script.

**Errors.** 0, with a message in the result, for a pattern that is not valid.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetBinding`

**Not in libztk yet.**

```c
const char *Tk_GetBinding(Tcl_Interp *interp, Tk_BindingTable bindingTable,
        ClientData object, const char *eventStr);
```

Gives the script of a binding, or NULL when it has none.

**Memory.** Tk owns the string.

**Errors.** NULL, with a message in the result, for a pattern that is not valid.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DeleteBinding`

**Not in libztk yet.**

```c
int Tk_DeleteBinding(Tcl_Interp *interp, Tk_BindingTable bindingTable,
        ClientData object, const char *eventStr);
```

Removes a binding.

**Memory.** Tk frees the script.

**Errors.** None. A binding that does not exist is not an error.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DeleteBindingTable`

**Not in libztk yet.**

```c
void Tk_DeleteBindingTable(Tk_BindingTable bindingTable);
```

Frees a table and each of its bindings.

**Memory.** The handle is not valid after the call.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateGenericHandler`

**Not in libztk yet.**

```c
void Tk_CreateGenericHandler(Tk_GenericProc *proc, ClientData clientData);
```

Calls PROC with CLIENTDATA for each X event of the application, before Tk handles it. PROC gives 0 to let Tk handle the event. `Tk_DeleteGenericHandler` removes the handler.

**Memory.** The caller owns CLIENTDATA.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
