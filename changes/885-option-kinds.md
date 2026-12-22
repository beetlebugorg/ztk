- **The value of a widget option has the type of Tk** (#885). `cget` and
  `configure` give the int 0 or 1 for a boolean, and a double for a fractional distance and for a
  floating-point option such as `-from`, as Tk does. The list of
  `configure` has the same types as `cget`. Python's `tkinter` reads these
  types, so `widget["exportselection"]` is an `int`.
