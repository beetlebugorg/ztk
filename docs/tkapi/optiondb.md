# The Tk C API: option database

The functions of the option database, and the rest of the functions of the option tables of [Option tables](options.md): the delete of a table and the two ends of a saved change. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stddef.h>
#include <stdio.h>
#include <tk.h>

typedef struct { int width; Tcl_Obj *text; } Rec;

static const Tk_OptionSpec specs[] = {
    {TK_OPTION_PIXELS, "-width", "width", "Width", "10", -1, offsetof(Rec, width), 0, NULL, 0},
    {TK_OPTION_STRING, "-text", "text", "Text", "", offsetof(Rec, text), -1, 0, NULL, 0},
    {TK_OPTION_END, NULL, NULL, NULL, NULL, 0, 0, 0, NULL, 0}};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Tk_AddOption(top, "*Gauge.text", "from the database", TK_INTERACTIVE_PRIO);
    Tk_Window w = Tk_CreateWindowFromPath(it, top, ".g", NULL);
    Tk_SetClass(w, "Gauge");
    printf("option: %s\n", Tk_GetOption(w, "text", "Text"));
    Tk_OptionTable table = Tk_CreateOptionTable(it, specs);
    Rec r = {0, NULL};
    Tk_InitOptions(it, (char *)&r, table, w);
    printf("init: %d %s\n", r.width, Tcl_GetString(r.text));
    Tk_SavedOptions saved;
    Tcl_Obj *objv[2] = {Tcl_NewStringObj("-width", -1), Tcl_NewStringObj("25", -1)};
    Tk_SetOptions(it, (char *)&r, table, 2, objv, w, &saved, NULL);
    printf("set: %d\n", r.width);
    Tk_RestoreSavedOptions(&saved);
    printf("restored: %d\n", r.width);
    Tk_SetOptions(it, (char *)&r, table, 2, objv, w, &saved, NULL);
    Tk_FreeSavedOptions(&saved);
    printf("kept: %d\n", r.width);
    Tk_FreeConfigOptions((char *)&r, table, w);
    Tk_DeleteOptionTable(table);
    printf("table deleted\n");
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
option: from the database
init: 10 from the database
set: 25
restored: 10
kept: 25
table deleted
```

## `Tk_AddOption`

**Not in libztk yet.**

```c
void Tk_AddOption(Tk_Window tkwin, const char *name, const char *value, int priority);
```

Adds the pattern NAME with VALUE to the option database of the main window of TKWIN, as `option add` does. PRIORITY is 0 to 100, or TK_WIDGET_DEFAULT_PRIO, TK_STARTUP_FILE_PRIO, TK_USER_DEFAULT_PRIO, or TK_INTERACTIVE_PRIO.

**Memory.** Tk copies NAME and VALUE.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetOption`

**Not in libztk yet.**

```c
Tk_Uid Tk_GetOption(Tk_Window tkwin, const char *name, const char *className);
```

Gives the value of the database entry that matches the option NAME and the class CLASSNAME of TKWIN, with the rules of `option get`, or NULL when none matches.

**Memory.** The value is a Tk_Uid that the caller does not free.

**Errors.** NULL when no entry matches.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DeleteOptionTable`

**Not in libztk yet.**

```c
void Tk_DeleteOptionTable(Tk_OptionTable optionTable);
```

Drops a reference to the table that `Tk_CreateOptionTable` gave, and frees it with the last reference.

**Memory.** The specs of the table stay with the caller.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_RestoreSavedOptions`

**Not in libztk yet.**

```c
void Tk_RestoreSavedOptions(Tk_SavedOptions *savePtr);
```

Puts back in the record the old values that `Tk_SetOptions` saved in SAVEPTR, and frees the new values. A widget calls it when a later step of `configure` fails.

**Memory.** Frees the new values and the extra blocks of SAVEPTR.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeSavedOptions`

**Not in libztk yet.**

```c
void Tk_FreeSavedOptions(Tk_SavedOptions *savePtr);
```

Frees the old values that `Tk_SetOptions` saved in SAVEPTR, when the new values stay.

**Memory.** Frees the old values and the extra blocks of SAVEPTR.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
