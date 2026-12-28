<!-- area: Widgets -->
- **A `text` on Linux has Control-d, Control-h, Control-k, Control-o, and Control-t, as in `wish`.** They did nothing before.
- **`insert` and `delete` of a `ttk::entry` give the answer of `-validatecommand`,** and `set` of a `ttk::combobox` or a `ttk::spinbox` gives the error text of a trace of its variable that fails, as in `wish`.
- **`hide` and `forget` of a `ttk::notebook` tab send `<Unmap>` to the page before they return,** and `<<NotebookTabChanged>>` comes as an event and not as an idle callback, as in `wish`.
- **Shift with an arrow in a `ttk::treeview` at the level of Tk 9.1 goes on from the row of the last key or click,** also with no focus item, as in `wish` 9.1.
- **`item -open` of a `ttk::treeview` gives the word that the script gave, such as `yes`,** and at the level of Tk 8.6 `true` or `false` after a key or a click.
