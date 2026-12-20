# The Tk C API: start Tk

The functions that start Tk in an interpreter, give its main window, make a window, and run the event loop. Each example is a whole program, checked on Tk and on libztk as [the index](README.md) tells.

## `Tk_Init`

```c
int Tk_Init(Tcl_Interp *interp);
```

Starts Tk in INTERP: it opens the display, makes the main window `.`, and adds the commands of Tk. A program calls `Tcl_Init` first. Run `Tk_Init` once for each interpreter.

**Memory.** None. `Tcl_DeleteInterp` or `destroy .` ends the main window.

**Errors.** Gives `TCL_ERROR` with a message in the result when the display does not open.

**Versions.** Tk 8.6, 9.0, and 9.1.

<!-- tkapi example -->
```c
#include <stdio.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    printf("no Tk: %s\n", Tk_MainWindow(it) == NULL ? "NULL" : "?");
    Tcl_ResetResult(it);
    if (Tcl_Init(it) != TCL_OK || Tk_Init(it) != TCL_OK) {
        printf("%s\n", Tcl_GetStringResult(it));
        return 1;
    }
    printf("main: %s\n", Tk_MainWindow(it) != NULL ? "yes" : "NULL");
    printf("windows: %d\n", Tk_GetNumMainWindows());
    Tcl_Eval(it, "winfo exists .");
    printf("winfo exists .: %s\n", Tcl_GetStringResult(it));
    Tcl_Eval(it, "destroy .");
    printf("windows: %d\n", Tk_GetNumMainWindows());
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
no Tk: NULL
main: yes
windows: 1
winfo exists .: 1
windows: 0
```

## `Tk_MainWindow`

```c
Tk_Window Tk_MainWindow(Tcl_Interp *interp);
```

Gives the main window of INTERP, or NULL when INTERP has no Tk. With NULL it puts a message in the result of INTERP. The example of `Tk_Init` shows both.

**Memory.** Tk owns the window.

**Errors.** NULL, with a message in the result.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetNumMainWindows`

```c
int Tk_GetNumMainWindows(void);
```

Gives the count of main windows of the thread: one for each interpreter with Tk whose window `.` exists. The example of `Tk_Init` shows the count before and after `destroy .`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateWindow`

```c
Tk_Window Tk_CreateWindow(Tcl_Interp *interp, Tk_Window parent,
        const char *name, const char *screenName);
```

Makes a child window NAME of PARENT, as a script sees it at the path of PARENT and NAME. With a SCREENNAME that is not NULL, it makes a toplevel on that screen. The window has no widget command.

**Memory.** Tk owns the window. `Tk_DestroyWindow` or `destroy` ends it.

**Errors.** NULL, with a message in the result, when PARENT has a child NAME.

**Versions.** Tk 8.6, 9.0, and 9.1.

<!-- tkapi example -->
```c
#include <stdio.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window w = Tk_CreateWindow(it, Tk_MainWindow(it), "pad", NULL);
    printf("%s\n", w != NULL ? "made" : Tcl_GetStringResult(it));
    Tcl_Eval(it, "winfo exists .pad");
    printf("winfo exists .pad: %s\n", Tcl_GetStringResult(it));
    w = Tk_CreateWindow(it, Tk_MainWindow(it), "pad", NULL);
    printf("%s\n", w != NULL ? "made" : Tcl_GetStringResult(it));
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
made
winfo exists .pad: 1
window name "pad" already exists in parent
```

## `Tk_MainLoop`

```c
void Tk_MainLoop(void);
```

Runs the event loop until no main window is left.

**Memory.** None.

**Errors.** None. An error of a script in an event goes to `bgerror`.

**Versions.** Tk 8.6, 9.0, and 9.1.

<!-- tkapi example -->
```c
#include <stdio.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tcl_Eval(it, "after 10 {puts tick; destroy .}");
    Tk_MainLoop();
    printf("loop ended, windows: %d\n", Tk_GetNumMainWindows());
    return 0;
}
```

Output:

```text
tick
loop ended, windows: 0
```
