# The buffer of the text widget

This folder is the memory of the `text` widget: its lines, marks, tags, and undo history. It has no paint code and uses no font. The widget itself, with its options, keys, scrolling, and paint, is in the `text*.zig` files of [../widgets/](../widgets).

## How it works

Follow a typed letter.

1. The binding `<Key>` of the class `Text` runs `insertTyped` in [../widgets/textbind.zig](../widgets/textbind.zig). It runs the widget command `insert`, which calls `insertText` in [../widgets/text.zig](../widgets/text.zig).
2. With `-undo 1`, `Stack.record` in [undo.zig](undo.zig) saves the change, so that it can be reversed.
3. `Buffer.insert` in [buffer.zig](buffer.zig) puts the letter in its line. It then moves the marks and the ranges of the tags that come after it. The caret is the mark `insert`, so it moves too.
4. Back in the widget, `textview.noteTextEdit` records which lines changed, and the next frame lays them out again and draws them.

A position (`Pos`) is a line and a count of characters. [index.zig](index.zig) turns an index of Tk, such as `insert linestart` or `end - 2 chars`, into a position.

## Where to look

| To change | Open |
|---|---|
| Lines, marks, words, and moves by character or grapheme | `buffer.zig` |
| What an index means | `index.zig` |
| Which text a tag covers, and the order of the tags | `tags.zig` |
| What one undo reverses | `undo.zig` |

## What to watch out for

- **Lines count from 0 here and from 1 in Tcl.** Line 0 of the buffer is line 1 of an index.
- **Characters are not bytes.** A line is UTF-8. `Buffer.byteAt` gives the byte offset of a position in its line.
- **Change text through `insertText` and `deleteText` of the widget,** never directly in the buffer. They also move the embedded windows, update the heights, and set the modified flag.
- **Peers share one buffer.** Each peer of `peer create` has its own `insert`, `current`, and `sel`. The function `data` of `../widgets/text.zig` puts those of the right peer into the buffer, so call it again after code that can use another peer.
- **A new tag option goes in `layout_opts` of `tags.zig` when it can change the height of a line.** Without that, the line keeps its old height.
- **The lines are a gap buffer.** Read them with `at`, because the records are not one run in memory.

## Test it

```sh
zig build test -Dtest-filter="buffer:"
zig build test -Dtest-filter=textw
```

The first runs the tests of the buffer, some of them with random edits. The second also runs the tests of the widget in [../tests/textw.zig](../tests/textw.zig).

## Read more

- [The text widget](https://beetlebug.org/ztk/widgets/text/): the user page.
