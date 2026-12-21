# The Tk C API: main program and console

The main program of `wish`, the parse of its flags, the init of a safe interpreter, the console window, and the old forms of the photo functions that the stubs table keeps for extensions of Tk 8.3 and 8.4. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows the functions of the page that run on every platform; the old photo forms are not in the headers of Tk 8.6 for new code:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

static int width = 100;
static char *title = "none";
static Tk_ArgvInfo table[] = {
    {"-width", TK_ARGV_INT, NULL, (char *)&width, "Width of the gauge"},
    {"-title", TK_ARGV_STRING, NULL, (char *)&title, "Title of the gauge"},
    {NULL, TK_ARGV_END, NULL, NULL, NULL}};

static int appInit(Tcl_Interp *it) {
    if (Tcl_Init(it) != TCL_OK || Tk_Init(it) != TCL_OK) return TCL_ERROR;
    int argc = 5;
    const char *argv[] = {"gauge", "-width", "250", "-title", "fuel"};
    Tk_ParseArgv(it, NULL, &argc, argv, table, TK_ARGV_NO_DEFAULTS);
    printf("parsed: %d %s, left %d\n", width, title, argc);
    argc = 2;
    const char *bad[] = {"gauge", "-colour"};
    int r = Tk_ParseArgv(it, NULL, &argc, bad, table, TK_ARGV_NO_LEFTOVERS);
    printf("bad: %d %s\n", r, Tcl_GetStringResult(it));
    Tcl_Interp *safe = Tcl_CreateSlave(it, "safe", 1);
    printf("safe init: %d\n", Tk_SafeInit(safe) == TCL_OK || *Tcl_GetStringResult(safe) != 0);
    Tk_InitConsoleChannels(it);
    printf("console window: %d\n", Tk_CreateConsoleWindow(it));
    printf("console exists: %s\n", Tcl_GetCommandInfo(it, "console", &(Tcl_CmdInfo){0}) ? "yes" : "no");
    fflush(stdout);
    Tcl_Exit(0);
    return TCL_OK;
}

int main(int argc, char **argv) {
    Tk_MainEx(argc, argv, appInit, Tcl_CreateInterp());
    return 0;
}
```

Output:

```text
parsed: 250 fuel, left 1
bad: 1 unrecognized argument "-colour"
safe init: 1
console window: 0
console exists: yes
```

## `Tk_MainEx`

**Not in libztk yet.**

```c
void Tk_MainEx(Tcl_Size argc, char **argv, Tcl_AppInitProc *appInitProc,
        Tcl_Interp *interp);
```

The main program of `wish` on INTERP: it reads the script name and the flags of ARGV, calls APPINITPROC, runs the script or reads commands, runs the event loop until the last window closes, and exits. `Tk_Main` is the macro that passes a new interpreter. In Tk 8.6, ARGC is an `int`.

**Memory.** It does not return.

**Errors.** An error of APPINITPROC or of the script goes to stderr, and the process exits with 1.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_MainExW`

**Not in libztk yet.**

```c
void Tk_MainExW(Tcl_Size argc, wchar_t **argv, Tcl_AppInitProc *appInitProc,
        Tcl_Interp *interp);
```

The form of `Tk_MainEx` with wide strings, for `wWinMain` on Windows. Other platforms do not have it.

**Memory.** It does not return.

**Errors.** As `Tk_MainEx`.

**Versions.** Tk 8.6, 9.0, and 9.1, on Windows.

## `Tk_ParseArgv`

**Not in libztk yet.**

```c
int Tk_ParseArgv(Tcl_Interp *interp, Tk_Window tkwin, int *argcPtr,
        const char **argv, const Tk_ArgvInfo *argTable, int flags);
```

Sets the variables of ARGTABLE from the flags of ARGV, and leaves the words it does not take in ARGV and *ARGCPTR. FLAGS has TK_ARGV_NO_DEFAULTS, TK_ARGV_NO_LEFTOVERS, TK_ARGV_NO_ABBREV, and TK_ARGV_DONT_SKIP_FIRST_ARG. The flag `-help` puts the help text of the table in the result.

**Memory.** The strings stay in ARGV.

**Errors.** TCL_ERROR, with a message, for an unknown flag with TK_ARGV_NO_LEFTOVERS, a bad value, or `-help`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SafeInit`

**Not in libztk yet.**

```c
int Tk_SafeInit(Tcl_Interp *interp);
```

Loads Tk into the safe interpreter INTERP with the commands that a safe interpreter may use.

**Memory.** None.

**Errors.** TCL_ERROR, with a message in the result of INTERP, when Tk cannot load.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_InitConsoleChannels`

**Not in libztk yet.**

```c
void Tk_InitConsoleChannels(Tcl_Interp *interp);
```

Makes the standard channels of Tcl write to and read from the console window, on the platforms with no terminal. Call it before `Tk_CreateConsoleWindow`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CreateConsoleWindow`

**Not in libztk yet.**

```c
int Tk_CreateConsoleWindow(Tcl_Interp *interp);
```

Makes the console window of `wish` in a new interpreter, and the command `console` in INTERP. It returns TCL_OK or TCL_ERROR.

**Memory.** Tk deletes the console with the application.

**Errors.** TCL_ERROR when the console script fails.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PhotoPutBlock_NoComposite`

**Not in libztk yet.**

```c
void Tk_PhotoPutBlock_NoComposite(Tk_PhotoHandle handle,
        Tk_PhotoImageBlock *blockPtr, int x, int y, int width, int height);
```

The form of `Tk_PhotoPutBlock` of Tk 8.3 with no interpreter and the TK_PHOTO_COMPOSITE_SET rule, for an extension built with `USE_COMPOSITELESS_PHOTO_PUT_BLOCK`. Tk 9 removed it.

**Memory.** As `Tk_PhotoPutBlock`.

**Errors.** It panics when it cannot get memory.

**Versions.** Tk 8.6.

## `Tk_PhotoPutZoomedBlock_NoComposite`

**Not in libztk yet.**

```c
void Tk_PhotoPutZoomedBlock_NoComposite(Tk_PhotoHandle handle,
        Tk_PhotoImageBlock *blockPtr, int x, int y, int width, int height,
        int zoomX, int zoomY, int subsampleX, int subsampleY);
```

The same old form of `Tk_PhotoPutZoomedBlock`. Tk 9 removed it.

**Memory.** As `Tk_PhotoPutZoomedBlock`.

**Errors.** It panics when it cannot get memory.

**Versions.** Tk 8.6.

## `Tk_PhotoPutBlock_Panic`

**Not in libztk yet.**

```c
void Tk_PhotoPutBlock_Panic(Tk_PhotoHandle handle,
        Tk_PhotoImageBlock *blockPtr, int x, int y, int width, int height,
        int compRule);
```

The form of `Tk_PhotoPutBlock` of Tk 8.4 with no interpreter, for an extension built with `USE_PANIC_ON_PHOTO_ALLOC_FAILURE`. Tk 9 removed it.

**Memory.** As `Tk_PhotoPutBlock`.

**Errors.** It panics when it cannot get memory.

**Versions.** Tk 8.6.

## `Tk_PhotoPutZoomedBlock_Panic`

**Not in libztk yet.**

```c
void Tk_PhotoPutZoomedBlock_Panic(Tk_PhotoHandle handle,
        Tk_PhotoImageBlock *blockPtr, int x, int y, int width, int height,
        int zoomX, int zoomY, int subsampleX, int subsampleY, int compRule);
```

The same old form of `Tk_PhotoPutZoomedBlock`. Tk 9 removed it.

**Memory.** As `Tk_PhotoPutZoomedBlock`.

**Errors.** It panics when it cannot get memory.

**Versions.** Tk 8.6.

## `Tk_PhotoExpand_Panic`

**Not in libztk yet.**

```c
void Tk_PhotoExpand_Panic(Tk_PhotoHandle handle, int width, int height);
```

The same old form of `Tk_PhotoExpand`. Tk 9 removed it.

**Memory.** As `Tk_PhotoExpand`.

**Errors.** It panics when it cannot get memory.

**Versions.** Tk 8.6.

## `Tk_PhotoSetSize_Panic`

**Not in libztk yet.**

```c
void Tk_PhotoSetSize_Panic(Tk_PhotoHandle handle, int width, int height);
```

The same old form of `Tk_PhotoSetSize`. Tk 9 removed it.

**Memory.** As `Tk_PhotoSetSize`.

**Errors.** It panics when it cannot get memory.

**Versions.** Tk 8.6.
