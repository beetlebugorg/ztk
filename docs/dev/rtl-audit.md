# Text from right to left in each widget: the audit

This page lists the defects of text from right to left (Hebrew, Arabic)
in the widgets of ztk, for ztk#2390. Each row is fixed, or has its own
issue.

The script `tools/rtl-audit.tcl` makes each widget of the list of
ztk#2390 with three strings: Hebrew (`שלום עולם`), Arabic
(`مرحبا بالعالم`), and a mixed string (`abc שלום 123 עולם def`). It
writes a picture of each widget, and for the widgets with an index it
prints the index of a click at five places from left to right:

```sh
zig-out/bin/ztk --headless --allow file,channels tools/rtl-audit.tcl OUT
```

Run on Linux x86_64 on 2026-12-14, with the fix of
row 3.

## How each widget lays out text

Each widget draws its text through `paint.zig`, which lays out each line
with `shape.cached` of `src/text/shape.zig`. So the visual order of the
runs (UAX #9) and the mirrored brackets are the same in each widget: the
label, the buttons, the menus, the message, the listbox, the cells and
the headings of `ttk::treeview`, the tabs of `ttk::notebook`, the canvas
text item (with `-angle` and `-justify`), and the entries. The title of a
window goes to the window system as it is, in logical order.

## Defects

| # | Widget | Defect | State |
|---|---|---|---|
| 1 | each widget | Arabic letters do not join: the layout of ztk has no contextual forms (the GSUB features `init`, `medi`, `fina`, and `isol`), so each letter shows its isolated form. | fixed: `src/text/arabic.zig` gives each letter its form in the Presentation Forms-B (ztk#2391) |
| 2 | each widget | The faces of the package have no Hebrew or Arabic letters, and ztk used no face of the system as a fallback for them, so the letters draw as boxes. The pictures of the audit show the order of the runs, and not the letters. | fixed with a window on Linux: `Fonts.coverMiss` adds a face of the installed fonts (ztk#2392); the headless backend keeps the faces of the package |
| 3 | canvas text item | A click on text from right to left gives the index of the end of the text at each place: `index t @x,y` gave `9 9 9 9 9` for the Hebrew string. | fixed: `shape.Run.charUnder`, now `8 6 4 2 0` |
| 4 | entry, spinbox, ttk::entry, ttk::combobox, ttk::spinbox, canvas text item | The selection draws as one rectangle from the caret of its first character to the caret of its last one. Over a run of the other direction, the rectangle covers characters out of the selection and leaves out selected ones. | fixed: `shape.Run.rangeSpans` |

## Rows with no defect

| Check | Widgets | Result |
|---|---|---|
| Click to an index | entry, spinbox, ttk::entry, ttk::combobox, ttk::spinbox | The Hebrew string gives `8 0 0 0 0` at 5% to 95% of the width: the text is at the left (as in Tk, with `-justify left`), its first character is at the right of the text, and a click past the text gives 0. |
| The box of a character | the entries | `bbox 0`, `1`, `2` of the Hebrew string are at x 76, 68, 59: from right to left. |
| Keys Left, Right, Home, End | the entries | They move in the logical order, as in Tk. |
| Copy | each widget | The selection and `get` give the text in logical order. |
| Selection, click, word moves | text | A selection of "abc שלום עולם def" from 1.2 to 1.5 draws a box for each piece, `bbox` and `index @x,y` follow the order on the screen, and Control-Right moves in the logical order, as in Tk. |
| Listbox, treeview, notebook, menus | | They have no index in a line: a click picks a row, a cell, a tab, or an entry. |
