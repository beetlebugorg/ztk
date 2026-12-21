# The Tk C API: text layout

The functions that break a string into lines in a font, measure the characters of the lines, and draw them, as a label, a button, and the canvas text item do. [Fonts](fonts.md) has `Tk_GetFont` and `Tk_TextWidth`. libztk does not have these yet, so the example runs only on Tk, as [the index](README.md) tells.

One example shows each function of the page:

<!-- tkapi example: not-in-libztk -->
```c
#include <stdio.h>
#include <tk.h>

int main(int argc, char **argv) {
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *it = Tcl_CreateInterp();
    Tcl_Init(it);
    Tk_Init(it);
    Tk_Window top = Tk_MainWindow(it);
    Tcl_Eval(it, "wm geometry . 200x100; update");
    Tk_Font font = Tk_GetFont(it, top, "{DejaVu Sans Mono} 10");
    int w, h;
    Tk_TextLayout lay = Tk_ComputeTextLayout(font, "one two three four", -1, 60,
        TK_JUSTIFY_LEFT, 0, &w, &h);
    Tk_FontMetrics fm;
    Tk_GetFontMetrics(font, &fm);
    printf("lines: %d, width <= 60: %d\n", h / fm.linespace, w <= 60);
    int x, y, cw, ch;
    Tk_CharBbox(lay, 8, &x, &y, &cw, &ch);
    printf("char 8 starts line 2: %d %d\n", x == 0, y == fm.linespace);
    printf("point to char: %d\n", Tk_PointToChar(lay, x + 1, y + 1));
    printf("distance inside: %d, below: %d\n", Tk_DistanceToTextLayout(lay, 1, 1) == 0,
        Tk_DistanceToTextLayout(lay, 1, h + 10) > 0);
    printf("intersect: %d %d\n", Tk_IntersectTextLayout(lay, 0, 0, 5, 5),
        Tk_IntersectTextLayout(lay, 0, h + 5, 5, 5));
    Tk_TextLayoutToPostscript(it, lay);
    printf("postscript: %s\n", Tcl_GetStringResult(it));
    Drawable d = Tk_WindowId(top);
    XGCValues gv;
    gv.font = Tk_FontId(font);
    gv.foreground = BlackPixelOfScreen(Tk_Screen(top));
    GC gc = Tk_GetGC(top, GCFont | GCForeground, &gv);
    Tk_DrawTextLayout(Tk_Display(top), d, gc, lay, 5, 5, 0, -1);
    Tk_UnderlineTextLayout(Tk_Display(top), d, gc, lay, 5, 5, 0);
    Tk_DrawChars(Tk_Display(top), d, gc, font, "plain", 5, 5, 90);
    Tk_UnderlineChars(Tk_Display(top), d, gc, font, "plain", 5, 90, 0, 5);
    printf("drawn\n");
    Tk_FreeGC(Tk_Display(top), gc);
    Tk_FreeTextLayout(lay);
    Tk_FreeFont(font);
    Tcl_DeleteInterp(it);
    return 0;
}
```

Output:

```text
lines: 3, width <= 60: 1
char 8 starts line 2: 1 1
point to char: 8
distance inside: 1, below: 1
intersect: 0 -1
postscript: [(one two)]
[(three)]
[(four)]

drawn
```

## `Tk_ComputeTextLayout`

**Not in libztk yet.**

```c
Tk_TextLayout Tk_ComputeTextLayout(Tk_Font tkfont, const char *string, int numChars,
        int wrapLength, Tk_Justify justify, int flags, int *widthPtr, int *heightPtr);
```

Breaks STRING into lines in TKFONT, as a label with `-wraplength` and `-justify` does: at each newline, and at a space before a line would pass WRAPLENGTH pixels (0 or less: no wrap). NUMCHARS is a count of characters, or -1 for the whole string. FLAGS can have `TK_IGNORE_TABS`, `TK_IGNORE_NEWLINES`, `TK_WHOLE_WORDS`, and `TK_AT_LEAST_ONE`. It stores the width and the height of the layout.

**Memory.** The layout keeps a pointer to STRING: the string must live as long as the layout. Free it with `Tk_FreeTextLayout`.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_FreeTextLayout`

**Not in libztk yet.**

```c
void Tk_FreeTextLayout(Tk_TextLayout layout);
```

Frees a layout. A NULL LAYOUT does nothing.

**Memory.** Free the layout before its font.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DrawTextLayout`

**Not in libztk yet.**

```c
void Tk_DrawTextLayout(Display *display, Drawable drawable, GC gc,
        Tk_TextLayout layout, int x, int y, int firstChar, int lastChar);
```

Draws the characters FIRSTCHAR up to LASTCHAR of LAYOUT, with its top left corner at X and Y, in the foreground and the font of GC. A LASTCHAR of -1 means the end.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_UnderlineTextLayout`

**Not in libztk yet.**

```c
void Tk_UnderlineTextLayout(Display *display, Drawable drawable, GC gc,
        Tk_TextLayout layout, int x, int y, int underline);
```

Underlines the character UNDERLINE of LAYOUT, as `-underline` marks the key of a widget. A number outside the layout draws nothing.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_PointToChar`

**Not in libztk yet.**

```c
int Tk_PointToChar(Tk_TextLayout layout, int x, int y);
```

Gives the index of the character of LAYOUT at the point X and Y, in the coordinates of the layout. A point above the layout gives the first character, and one below gives the count of characters.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_CharBbox`

**Not in libztk yet.**

```c
int Tk_CharBbox(Tk_TextLayout layout, int index, int *xPtr, int *yPtr,
        int *widthPtr, int *heightPtr);
```

Stores the box of the character INDEX of LAYOUT, and gives 1. Each pointer may be NULL.

**Memory.** The caller owns the ints.

**Errors.** 0, with nothing stored, when INDEX is outside the layout.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DistanceToTextLayout`

**Not in libztk yet.**

```c
int Tk_DistanceToTextLayout(Tk_TextLayout layout, int x, int y);
```

Gives the distance in pixels from the point to the nearest character of LAYOUT, or 0 when the point is on a character. The canvas text item uses it for `find closest`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_IntersectTextLayout`

**Not in libztk yet.**

```c
int Tk_IntersectTextLayout(Tk_TextLayout layout, int x, int y, int width, int height);
```

Gives 1 when the rectangle holds each character of LAYOUT, -1 when it touches none, and 0 when it overlaps some.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_TextLayoutToPostscript`

**Not in libztk yet.**

```c
void Tk_TextLayoutToPostscript(Tcl_Interp *interp, Tk_TextLayout layout);
```

Appends to the result of INTERP the lines of LAYOUT as PostScript strings, one `[(...)]` for each line, as the canvas text item writes them in `postscript`.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_DrawChars`

**Not in libztk yet.**

```c
void Tk_DrawChars(Display *display, Drawable drawable, GC gc, Tk_Font tkfont,
        const char *source, int numBytes, int x, int y);
```

Draws NUMBYTES bytes of SOURCE on one line in TKFONT, with the base line at Y. It does not wrap and does not expand a tab.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.

## `Tk_UnderlineChars`

**Not in libztk yet.**

```c
void Tk_UnderlineChars(Display *display, Drawable drawable, GC gc,
        Tk_Font tkfont, const char *source, int x, int y, int firstByte, int lastByte);
```

Underlines the bytes FIRSTBYTE up to LASTBYTE of a string that `Tk_DrawChars` drew at X and the base line Y.

**Memory.** None.

**Errors.** None.

**Versions.** Tk 8.6, 9.0, and 9.1.
