<!-- area: compatibility -->
- A labelframe with no content asks for its `-width` and `-height`, as Tk does: the size of its label counts only when it manages a widget. `ttk::style theme use` and the tab `-state` of a notebook give the error codes of Tk (#691).
