# term: the terminal widget

`ztk::terminal` is a terminal inside a window. It can run a program, run the Tcl shell of ztcl, or show bytes that a script writes. The library libghostty-vt, which comes with ztcl, reads the escape sequences and holds the screen. The code here connects it to ztk: the keys, the mouse, the selection, the scroll, and the paint.

## How it works

The path of the up arrow in a terminal that runs `sh`:

1. `onEvent` in `widget.zig` passes the key event to `onKey`. `encode` in `keys.zig` turns it into the bytes `ESC [ A`.
2. `send` writes the bytes to the pseudo-terminal of the program.
3. The program answers. `tick`, on a timer of the widget, reads the output and calls `Screen.write` (`core.zig`), which gives the bytes to libghostty-vt.
4. `afterOutput` asks for a paint. `paintTerminal` draws each row in two passes: the backgrounds of the cells, then the text, with each glyph at the left edge of its cell.

With `-shell 1` the bytes go to the shell of ztcl in the same interpreter. With no program and no shell they go to the script of `-inputcommand`.

## Where to look

| To change | Open |
|---|---|
| The bytes of a key | `keys.zig` |
| Lines and block characters | `boxdraw.zig` |
| Copy, paste, the wheel, or mouse reports | `onEvent` and the functions after it in `widget.zig` |
| Colors and the cursor | `cellColors` and `paintTerminal` in `widget.zig` |
| How the widget reads the screen | `Screen` in `core.zig` |
| An escape sequence | libghostty-vt, through `ztcl::vt` in the ztcl repository |

## What to watch out for

- `-command` runs `ztcl::pty spawn` in the interpreter, so it needs the capability `exec`. Such a program is outside the sandbox.
- A command in the shell can destroy the widget that the shell runs in. The shell is in a box of its own on the heap (`ShellBox`). After the call of the shell, `feedShell` tests `box.w` and frees the box when the widget is gone. Do not read the widget there before that test.
- `lineAt` gives a pointer into a ring of four lines. A fifth call reuses the first one.
- Line 0 is the oldest line of the scrollback, and the screen comes after it.
- The widget reads the program on a timer: each 8 ms while the program writes, and each 32 ms when it is quiet. The timer and the channel end in `teardown`.

## How to test it

```sh
zig build test -Dtest-filter=terminal
```

The tests of the widget are in `src/tests/terminal.zig`. The filters `"key encoding"` and `"box drawing"` select the tests of `keys.zig` and `boxdraw.zig`.

## More

- [The terminal page for users](https://beetlebug.org/ztk/widgets/terminal/)
- [The design and the limits](../../docs/dev/terminal.md)
- [libghostty-vt in ztk](../../docs/dev/libghostty.md)
