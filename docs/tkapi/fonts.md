# The Tk C API: fonts

The functions that get a font and measure text with it. libztk does not have them yet, so the example runs only on Tk, as [the index](README.md) tells. The sizes of a font depend on the fonts of the system, so the example prints checks, not sizes.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <stdlib.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window win = Tk_MainWindow(it);
    Tk_Font f = Tk_GetFont(it, win, "TkFixedFont");
    printf("name: %s\n", Tk_NameOfFont(f));
    Tk_FontMetrics fm;
    Tk_GetFontMetrics(f, &fm);
    printf("linespace = ascent + descent: %d\n", fm.linespace == fm.ascent + fm.descent);
    int a = Tk_TextWidth(f, "a", 1), ab = Tk_TextWidth(f, "ab", 2);
    printf("fixed: %d\n", a > 0 && ab == 2 * a);
    Tcl_Eval(it, "font measure TkFixedFont ab");
    printf("same as font measure: %d\n", atoi(Tcl_GetStringResult(it)) == ab);
    int len;
    int n = Tk_MeasureChars(f, "abcdef", 6, 3 * a, 0, &len);
    printf("chars in 3 widths: %d, width ok: %d\n", n, len == 3 * a);
    printf("bad: %s\n", Tk_GetFont(it, win, "{") == NULL && Tcl_StringMatch(Tcl_GetStringResult(it), "font \"{\" do*t exist") ? "no such font" : "?");
    Tk_FreeFont(f);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
name: TkFixedFont
linespace = ascent + descent: 1
fixed: 1
same as font measure: 1
chars in 3 widths: 3, width ok: 1
bad: no such font
```

## `Tk_GetFont`

**Not in libztk yet.**

```c
Tk_Font Tk_GetFont(Tcl_Interp *interp, Tk_Window tkwin, const char *string);
```

Gives the font of STRING: a named font, such as `TkFixedFont`, or a description, such as `{Helvetica 12 bold}`. `Tk_AllocFontFromObj` does the same from a `Tcl_Obj`.

**Memory.** Each call takes a reference. `Tk_FreeFont` drops it.

**Errors.** NULL, with a message in the result, for a string that is not a font. Tk 8.6 says `doesn't exist` and Tk 9 says `does not exist`.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_NameOfFont`

**Not in libztk yet.**

```c
const char *Tk_NameOfFont(Tk_Font tkfont);
```

Gives the string that made the font.

**Memory.** Tk owns the string.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_GetFontMetrics`

**Not in libztk yet.**

```c
void Tk_GetFontMetrics(Tk_Font tkfont, Tk_FontMetrics *fmPtr);
```

Puts the ascent, the descent, and the line space of the font in FMPTR, as `font metrics` gives them. The line space is the ascent and the descent.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_TextWidth`

**Not in libztk yet.**

```c
int Tk_TextWidth(Tk_Font tkfont, const char *string, Tcl_Size numBytes);
```

Gives the width in pixels of the first NUMBYTES bytes of STRING, as `font measure` does. In Tk 8.6, NUMBYTES is an `int`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_MeasureChars`

**Not in libztk yet.**

```c
int Tk_MeasureChars(Tk_Font tkfont, const char *source, Tcl_Size numBytes,
        int maxPixels, int flags, int *lengthPtr);
```

Gives the count of bytes of SOURCE that fit in MAXPIXELS, and their width in LENGTHPTR. The flags `TK_WHOLE_WORDS`, `TK_AT_LEAST_ONE`, and `TK_PARTIAL_OK` change where it stops. In Tk 8.6, NUMBYTES is an `int`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeFont`

**Not in libztk yet.**

```c
void Tk_FreeFont(Tk_Font tkfont);
```

Drops a reference of `Tk_GetFont`.

**Memory.** Tk frees the font with its last reference.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
