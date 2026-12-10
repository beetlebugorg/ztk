The clipboard and the PRIMARY selection follow Tk in more cases:

- `clipboard get` reads the type as its last word, such as `clipboard get TARGETS`, and gives the targets `TARGETS`, `TK_APPLICATION`, and `TK_WINDOW`.
- A type keeps the format of its first `clipboard append`: another format gives an error.
- After `selection clear -selection CLIPBOARD` or a `selection own` of CLIPBOARD, `clipboard get` has no data until the next `append` or `clear`.
- `info loaded` lists Tk as `{{} Tk}`, so a script finds the command that loads Tk into a child interpreter.
- A listbox with `-exportselection` owns PRIMARY when it selects an element.
- `ttk::spinbox::Spin` steps a ttk spinbox and selects its text.
