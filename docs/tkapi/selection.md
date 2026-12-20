# The Tk C API: selection, clipboard, atoms, and grab

The functions of the X selections and the clipboard, the atoms that name them, and the grab of the pointer and the keys, as the commands `selection`, `clipboard`, and `grab` use them. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <string.h>
#include <tk.h>

static int give(ClientData cd, int offset, char *buf, int max) {
    const char *s = (const char *)cd;
    int n = (int)strlen(s) - offset;
    if (n > max) n = max;
    if (n < 0) n = 0;
    memcpy(buf, s + offset, n);
    return n;
}

static int got(ClientData cd, Tcl_Interp *it, const char *part) {
    Tcl_DStringAppend((Tcl_DString *)cd, part, -1);
    return TCL_OK;
}

static void lost(ClientData cd) {
    printf("lost: %s\n", (const char *)cd);
}

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window win = Tk_MainWindow(it);
    Atom primary = Tk_InternAtom(win, "PRIMARY");
    Atom string = Tk_InternAtom(win, "STRING");
    Atom a = Tk_InternAtom(win, "MY_ATOM");
    printf("atom: %s %d\n", Tk_GetAtomName(win, a), Tk_InternAtom(win, "MY_ATOM") == a);
    Tk_CreateSelHandler(win, primary, string, give, (ClientData)"from C", string);
    Tk_OwnSelection(win, primary, lost, (ClientData)"first owner");
    Tcl_DString ds;
    Tcl_DStringInit(&ds);
    int r = Tk_GetSelection(it, win, primary, string, got, &ds);
    printf("get: %d %s\n", r, Tcl_DStringValue(&ds));
    Tcl_DStringFree(&ds);
    Tcl_Eval(it, "selection get");
    printf("selection get: %s\n", Tcl_GetStringResult(it));
    Tk_ClearSelection(win, primary);
    printf("after clear: %d\n", Tcl_Eval(it, "selection get"));
    Tk_DeleteSelHandler(win, primary, string);
    Tk_ClipboardClear(it, win);
    Tk_ClipboardAppend(it, win, string, string, "clip");
    Tk_ClipboardAppend(it, win, string, string, "board");
    Tcl_Eval(it, "clipboard get");
    printf("clipboard: %s\n", Tcl_GetStringResult(it));
    Tcl_Eval(it, "update");
    printf("grab: %d\n", Tk_Grab(it, win, 0));
    Tcl_Eval(it, "grab current");
    printf("grab current: %s\n", Tcl_GetStringResult(it));
    Tk_Ungrab(win);
    Tcl_Eval(it, "grab current");
    printf("after ungrab: [%s]\n", Tcl_GetStringResult(it));
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
atom: MY_ATOM 1
get: 0 from C
selection get: from C
lost: first owner
after clear: 1
clipboard: clipboard
grab: 0
grab current: .
after ungrab: []
```

## `Tk_InternAtom`

**Not in libztk yet.**

```c
Atom Tk_InternAtom(Tk_Window tkwin, const char *name);
```

Gives the atom of NAME on the display of TKWIN, and makes it when the display has none. Tk keeps a cache, so a second call with the same name asks the server nothing.

**Memory.** Tk owns the cache of atoms. The caller frees nothing.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetAtomName`

**Not in libztk yet.**

```c
const char *Tk_GetAtomName(Tk_Window tkwin, Atom atom);
```

Gives the name of ATOM on the display of TKWIN. An atom that the display does not have gives the string `?bad atom?`.

**Memory.** Tk owns the string. It stays valid while the display is open.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateSelHandler`

**Not in libztk yet.**

```c
void Tk_CreateSelHandler(Tk_Window tkwin, Atom selection, Atom target,
        Tk_SelectionProc *proc, ClientData clientData, Atom format);
```

Sets PROC as the handler of the selection SELECTION in the form TARGET while TKWIN owns it. Tk calls PROC with an offset and a buffer, and PROC writes at most MAX bytes from that offset and gives the count. A count equal to MAX makes Tk call it again. A second call for the same selection and target replaces the handler. FORMAT is the type of the data, such as `STRING`.

**Memory.** Tk keeps the handler until `Tk_DeleteSelHandler` or the destroy of TKWIN. The caller keeps CLIENTDATA valid while the handler lives.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DeleteSelHandler`

**Not in libztk yet.**

```c
void Tk_DeleteSelHandler(Tk_Window tkwin, Atom selection, Atom target);
```

Removes the handler of SELECTION and TARGET of TKWIN. A pair with no handler does nothing.

**Memory.** Tk frees its record. The caller frees its client data.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_OwnSelection`

**Not in libztk yet.**

```c
void Tk_OwnSelection(Tk_Window tkwin, Atom selection,
        Tk_LostSelProc *proc, ClientData clientData);
```

Makes TKWIN the owner of SELECTION. When another window or application takes it, or `Tk_ClearSelection` clears it, Tk calls PROC once with CLIENTDATA. PROC may be NULL.

**Memory.** The caller keeps CLIENTDATA valid until PROC runs or TKWIN is destroyed.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_ClearSelection`

**Not in libztk yet.**

```c
void Tk_ClearSelection(Tk_Window tkwin, Atom selection);
```

Clears SELECTION on the display of TKWIN, so no window owns it. The lost proc of the owner of this application runs.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetSelection`

**Not in libztk yet.**

```c
int Tk_GetSelection(Tcl_Interp *interp, Tk_Window tkwin, Atom selection,
        Atom target, Tk_GetSelProc *proc, ClientData clientData);
```

Gets SELECTION in the form TARGET for TKWIN, and calls PROC with each piece of it, in order. When this application owns the selection, Tk calls its handlers with no round trip to the server. It gives `TCL_OK`, or the first code that is not `TCL_OK` of PROC.

**Memory.** Each piece is valid only during its call of PROC. Copy it to keep it, as the example does with a `Tcl_DString`.

**Errors.** `TCL_ERROR` with a message in INTERP when no window owns the selection, the owner does not answer, or it has no handler of TARGET. The example shows the code 1 of `selection get` after a clear.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_ClipboardClear`

**Not in libztk yet.**

```c
int Tk_ClipboardClear(Tcl_Interp *interp, Tk_Window tkwin);
```

Empties the clipboard of the display of TKWIN and makes this application its owner, as `clipboard clear` does.

**Memory.** Tk frees the old data of the clipboard.

**Errors.** `TCL_ERROR` with a message in INTERP when Tk cannot make the clipboard window.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_ClipboardAppend`

**Not in libztk yet.**

```c
int Tk_ClipboardAppend(Tcl_Interp *interp, Tk_Window tkwin, Atom target,
        Atom format, const char *buffer);
```

Adds BUFFER to the data of the clipboard in the form TARGET, as `clipboard append` does. Call `Tk_ClipboardClear` first: the data of the earlier owner is not kept.

**Memory.** Tk copies BUFFER. The caller keeps its string.

**Errors.** `TCL_ERROR` with a message in INTERP when another application owns the clipboard, or when FORMAT differs from the format of the earlier data of TARGET.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Grab`

**Not in libztk yet.**

```c
int Tk_Grab(Tcl_Interp *interp, Tk_Window tkwin, int grabGlobal);
```

Sets a grab on TKWIN, as `grab set` does, or `grab -global` when GRABGLOBAL is not 0. The pointer and key events of the application go to TKWIN and its descendants. A grab of another window of the display ends first. The window must be mapped: the example runs `update` first.

**Memory.** None.

**Errors.** `TCL_ERROR` with a message in INTERP when another application has the grab, or the window is not viewable.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_Ungrab`

**Not in libztk yet.**

```c
void Tk_Ungrab(Tk_Window tkwin);
```

Ends the grab of TKWIN, as `grab release` does. A window with no grab does nothing.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
