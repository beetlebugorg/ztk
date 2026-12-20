# The Tk C API: option tables

The functions that give a widget of C its options: a table of `Tk_OptionSpec` records says the name of each option, its database names, its default, its type, and where its value goes in the record of the widget. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <stddef.h>
#include <tk.h>

typedef struct {
    int width;
    char *title;
    Tcl_Obj *colorObj;
} Box;

static const Tk_OptionSpec specs[] = {
    {TK_OPTION_INT, "-width", "width", "Width", "10", -1, offsetof(Box, width), 0, NULL, 0},
    {TK_OPTION_STRING, "-title", "title", "Title", "box", -1, offsetof(Box, title), 0, NULL, 0},
    {TK_OPTION_COLOR, "-color", "color", "Color", "red", offsetof(Box, colorObj), -1, 0, NULL, 0},
    {TK_OPTION_END, NULL, NULL, NULL, NULL, 0, -1, 0, NULL, 0}
};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window win = Tk_MainWindow(it);
    Tk_OptionTable table = Tk_CreateOptionTable(it, specs);
    Box box = {0};
    Tk_InitOptions(it, (char *)&box, table, win);
    printf("init: %d %s %s\n", box.width, box.title, Tcl_GetString(box.colorObj));
    Tcl_Obj *words[] = {Tcl_NewStringObj("-width", -1), Tcl_NewStringObj("42", -1),
                        Tcl_NewStringObj("-title", -1), Tcl_NewStringObj("big", -1)};
    Tk_SavedOptions saved;
    Tk_SetOptions(it, (char *)&box, table, 4, words, win, &saved, NULL);
    Tk_FreeSavedOptions(&saved);
    printf("set: %d %s\n", box.width, box.title);
    Tcl_Obj *bad[] = {Tcl_NewStringObj("-width", -1), Tcl_NewStringObj("wide", -1)};
    if (Tk_SetOptions(it, (char *)&box, table, 2, bad, win, &saved, NULL) != TCL_OK) {
        printf("error: %s\n", Tcl_GetStringResult(it));
    }
    printf("kept: %d\n", box.width);
    Tcl_Obj *v = Tk_GetOptionValue(it, (char *)&box, table, Tcl_NewStringObj("-title", -1), win);
    printf("get -title: %s\n", Tcl_GetString(v));
    Tcl_Obj *info = Tk_GetOptionInfo(it, (char *)&box, table, Tcl_NewStringObj("-width", -1), win);
    printf("info -width: %s\n", Tcl_GetString(info));
    Tk_FreeConfigOptions((char *)&box, table, win);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
init: 10 box red
set: 42 big
error: expected integer but got "wide"
kept: 42
get -title: big
info -width: -width width Width 10 42
```

A `Tk_OptionSpec` has the type, the option name, the name and the class in the option database, the default, the offset of a `Tcl_Obj *` of the value in the record or -1, the offset of the C value in the record or -1, flags, client data of the type, and a mask that `Tk_SetOptions` gives back for each changed option. The table ends with `TK_OPTION_END`.

## `Tk_CreateOptionTable`

**Not in libztk yet.**

```c
Tk_OptionTable Tk_CreateOptionTable(Tcl_Interp *interp,
        const Tk_OptionSpec *templatePtr);
```

Makes a table from the specs of TEMPLATEPTR. The interpreter keeps one table for each array of specs, so a second call with the same array gives the same table.

**Memory.** The array of specs must live as long as the interpreter. `Tk_DeleteOptionTable` drops a reference.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_InitOptions`

**Not in libztk yet.**

```c
int Tk_InitOptions(Tcl_Interp *interp, char *recordPtr,
        Tk_OptionTable optionTable, Tk_Window tkwin);
```

Sets each option of the record to its value from the option database of TKWIN, or else to its default.

**Memory.** The record holds references to the values. `Tk_FreeConfigOptions` frees them.

**Errors.** `TCL_ERROR` with a message in the result when a default is not valid for its type.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_SetOptions`

**Not in libztk yet.**

```c
int Tk_SetOptions(Tcl_Interp *interp, char *recordPtr,
        Tk_OptionTable optionTable, Tcl_Size objc, Tcl_Obj *const objv[],
        Tk_Window tkwin, Tk_SavedOptions *savePtr, int *maskPtr);
```

Sets the options of the words OBJV, pairs of a name and a value, as `configure` does. With SAVEPTR, the old values go there: `Tk_RestoreSavedOptions` puts them back, and `Tk_FreeSavedOptions` frees them. MASKPTR gets the OR of the masks of the changed options. In Tk 8.6, OBJC is an `int`.

**Memory.** As `Tk_InitOptions`. The caller frees or restores SAVEPTR.

**Errors.** `TCL_ERROR` with a message in the result for a name that the table does not have or a value of the wrong type. Each option of the call then has its old value again, also an option before the bad one: in the example the width stays 42.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetOptionValue`

**Not in libztk yet.**

```c
Tcl_Obj *Tk_GetOptionValue(Tcl_Interp *interp, char *recordPtr,
        Tk_OptionTable optionTable, Tcl_Obj *namePtr, Tk_Window tkwin);
```

Gives the value of one option, as `cget` does.

**Memory.** The value has no reference of the caller.

**Errors.** NULL, with a message in the result, for a name that the table does not have.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetOptionInfo`

**Not in libztk yet.**

```c
Tcl_Obj *Tk_GetOptionInfo(Tcl_Interp *interp, char *recordPtr,
        Tk_OptionTable optionTable, Tcl_Obj *namePtr, Tk_Window tkwin);
```

Gives the list of `configure` for one option: the name, the database name and class, the default, and the value. With NAMEPTR NULL, it gives the list of each option.

**Memory.** The value has no reference of the caller.

**Errors.** NULL, with a message in the result, for a name that the table does not have.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeConfigOptions`

**Not in libztk yet.**

```c
void Tk_FreeConfigOptions(char *recordPtr, Tk_OptionTable optionTable,
        Tk_Window tkwin);
```

Frees the values of each option of the record, as a widget does when it is destroyed.

**Memory.** The record keeps no value after it.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
