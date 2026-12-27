<!-- area: Platforms -->
- **A touch that begins while the script of the last tap waits gets its own press and release** (#2560). A `<ButtonRelease-1>` binding with a `vwait` held the state of its finger until it ended, so the next touch counted as a second finger: its moves came, and its `<ButtonPress-1>` and `<ButtonRelease-1>` did not.
