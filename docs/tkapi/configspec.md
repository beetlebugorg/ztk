# The Tk C API: configuration specs

The old way for a widget to parse its options: a table of `Tk_ConfigSpec` gives the name, the type, the default, and the offset in the widget record of each option, and these functions set, read, and free the fields. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <stdlib.h>
#include <tk.h>

/* A record with three options, in the table of Tk_ConfigSpec. */
typedef struct {
    int width;
    XColor *color;
    char *text;
} Gauge;

static Tk_ConfigSpec specs[] = {
    {TK_CONFIG_PIXELS, "-width", "width", "Width", "40", Tk_Offset(Gauge, width), 0, NULL},
    {TK_CONFIG_COLOR, "-color", "color", "Color", "red", Tk_Offset(Gauge, color), 0, NULL},
    {TK_CONFIG_STRING, "-text", "text", "Text", "", Tk_Offset(Gauge, text), 0, NULL},
    {TK_CONFIG_END, NULL, NULL, NULL, NULL, 0, 0, NULL}};

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Gauge g = {0, NULL, NULL};
    const char *args[] = {"-width", "2c", "-text", "fuel"};
    int r = Tk_ConfigureWidget(it, top, specs, 4, args, (char *)&g, 0);
    printf("configure: %d, text: %s, color: %s\n", r, g.text, Tk_NameOfColor(g.color));
    Tcl_Eval(it, "winfo pixels . 2c");
    printf("width is 2c: %d\n", g.width == atoi(Tcl_GetStringResult(it)));
    Tk_ConfigureInfo(it, top, specs, (char *)&g, "-text", 0);
    printf("info: %s\n", Tcl_GetStringResult(it));
    Tk_ConfigureValue(it, top, specs, (char *)&g, "-color", 0);
    printf("value: %s\n", Tcl_GetStringResult(it));
    const char *bad[] = {"-colour", "blue"};
    r = Tk_ConfigureWidget(it, top, specs, 2, bad, (char *)&g, TK_CONFIG_ARGV_ONLY);
    printf("bad: %d %s\n", r, Tcl_GetStringResult(it));
    Tk_FreeOptions(specs, (char *)&g, Tk_Display(top), 0);
    printf("freed: %d %d\n", g.text == NULL, g.color == NULL);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
configure: 0, text: fuel, color: red
width is 2c: 1
info: -text text Text {} fuel
value: red
bad: 1 unknown option "-colour"
freed: 1 1
```

## `Tk_ConfigureWidget`

**Not in libztk yet.**

```c
int Tk_ConfigureWidget(Tcl_Interp *interp, Tk_Window tkwin,
        const Tk_ConfigSpec *specs, int argc, const char **argv,
        char *widgRec, int flags);
```

Sets the fields of the record WIDGREC from the option and value pairs of ARGV, at the offsets of SPECS. With no TK_CONFIG_ARGV_ONLY in FLAGS, it first fills each field that ARGV does not name from the option database and from the default of its spec. It returns TCL_OK or TCL_ERROR.

**Memory.** Tk allocates a string, a color, a font, a border, a bitmap, and a cursor of a field, and frees the old value of a field that it sets again. `Tk_FreeOptions` frees them.

**Errors.** TCL_ERROR, with a message in the result of INTERP, for an unknown option or a value that does not parse. The fields before the bad pair keep their new values.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 keeps them for old widgets; a new widget uses the option tables of [Option tables](options.md).

## `Tk_ConfigureInfo`

**Not in libztk yet.**

```c
int Tk_ConfigureInfo(Tcl_Interp *interp, Tk_Window tkwin,
        const Tk_ConfigSpec *specs, char *widgRec,
        const char *argvName, int flags);
```

Puts in the result of INTERP the list of the option ARGVNAME, its database name, its class, its default, and its value in WIDGREC, as `configure -option` gives. With a NULL ARGVNAME, it gives a list of such a list for each option.

**Memory.** The result belongs to INTERP.

**Errors.** TCL_ERROR for an unknown option.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 keeps them for old widgets; a new widget uses the option tables of [Option tables](options.md).

## `Tk_ConfigureValue`

**Not in libztk yet.**

```c
int Tk_ConfigureValue(Tcl_Interp *interp, Tk_Window tkwin,
        const Tk_ConfigSpec *specs, char *widgRec,
        const char *argvName, int flags);
```

Puts in the result of INTERP the value of the option ARGVNAME in WIDGREC, as `cget` gives.

**Memory.** The result belongs to INTERP.

**Errors.** TCL_ERROR for an unknown option.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 keeps them for old widgets; a new widget uses the option tables of [Option tables](options.md).

## `Tk_FreeOptions`

**Not in libztk yet.**

```c
void Tk_FreeOptions(const Tk_ConfigSpec *specs, char *widgRec,
        Display *display, int needFlags);
```

Frees each value of WIDGREC that `Tk_ConfigureWidget` allocated, and sets its field to NULL or None. With NEEDFLAGS other than 0, it frees only the fields of the specs that have one of those flags.

**Memory.** The record itself stays with the caller.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1. Tk 9 keeps them for old widgets; a new widget uses the option tables of [Option tables](options.md).
