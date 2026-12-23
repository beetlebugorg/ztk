- **A delete key in a readonly `ttk::entry` moves the insert cursor**
  (#2503). BackSpace, Delete, Control-h, and Control-d with a selection
  put the cursor at the start of the selection and keep the text, as in
  `wish`; so do a disabled entry, `ttk::spinbox`, and `ttk::combobox`.
  At Tcl 8.6 the index `{}` of these widgets is the end of the text.
