A toplevel embedded with `-use` in the same app follows Tk in more cases:

- `wm iconify` and `wm deiconify` give the error `it is an embedded window`.
- `wm stackorder` does not list it.
- `winfo rootx`, `winfo rooty`, and `winfo containing` see it at the place of its container.
- Its container stays when the app of the embedded window ends.

Before the first idle update, `wm geometry` of a new toplevel gives `1x1+0+0`, and `wm stackorder` does not list it.
