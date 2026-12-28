<!-- area: Compatibility -->
- **A read of an option gives the type of Tk** (ztk#2515). In Python, `label["width"]` of a `ttk` label gives the int 402. It gave the string `'402'`.
  - `-width`, `-height`, `-length`, and `-wraplength` of a `ttk` widget keep the text of the script, such as `403.4` and `10c`. ztk rounded it to pixels.
  - `-padding`, `-tabs`, and `-displaycolumns` are lists of numbers.
  - A check button, a radio button, a `ttk` scale, and a menu entry write a number to their variable for a number.
  - `panedwindow panecget`, `grid info`, `pack info`, `wm resizable`, `wm minsize`, and `wm attributes` give numbers and lists. `place info` and the `state` of a `ttk` widget give one text.
  - `-exportselection` of a `ttk` widget and `-striped` of a tree view give 0 or 1.
  - The values, the text, and the ids of a tree view keep their types, also in `set` and `selection`.
  - `cget -width` of a photo gives text, and `configure -width` gives one text. `-data` and `-format` keep their types.
