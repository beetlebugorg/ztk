# The CSS parser

ztk styles its widgets with a subset of CSS. This folder reads a style sheet and answers one question: does this selector match this widget? It does not pick the winning rule. That is the job of [../style.zig](../style.zig), which computes the final style of a widget.

## How it works

Follow `Button:hover { background-color: #e00 }` from `ztk::style add`.

1. `parse` in [parse.zig](parse.zig) copies the text and reads it through the tokenizer ([token.zig](token.zig)).
2. The part before `{` becomes a `Selector`: the type `Button` with the pseudo-class `hover`. The rest becomes a `Decl`: the property and the tokens of its value. The value stays as tokens, because a `var()` in it has no meaning until a widget uses it.
3. [support.zig](support.zig) adds a message when the value has a part that ztk does not support.
4. Later the pointer enters a button. The `hover` bit of the widget changes, and its style is computed again. `matches` in [select.zig](select.zig) now returns true.
5. `StyleSet.compute` in `../style.zig` sorts the matching rules and applies each declaration. For the color it calls `parseColor` in [value.zig](value.zig).

## Where to look

| To change | Open |
|---|---|
| Which properties, selectors, and `@` rules exist | `parse.zig` |
| When a pseudo-class or a `:state()` matches | `select.zig` |
| How a color, a length, or a grid value is read | `value.zig` |
| The warning for a value that ztk does not support | `support.zig` |
| Strings, numbers, and comments | `token.zig` |
| What a property does to a widget | `../style.zig` |

To add a property:

1. Add it to `Prop` and to `prop_names` in `parse.zig`.
2. Add a field to `Style` in `../style.zig`, and set the field in `Ctx.apply`. That function has one switch for `inherit` and `initial` and one for the other values.
3. Use the field in the paint or the layout.
4. Add a row to `docs/styling.md` and a test.

## What to watch out for

- **A bad sheet is never an error.** The parser drops the bad part, records a message with its line, and goes on. The input comes from a script or a file, so use no `unreachable` and check each index.
- **Matching rules are cached.** Two widgets with the same facts share one result. A selector that tests a new fact needs that fact in `describe` or `matchKey` of `../style.zig`, or a widget keeps an old style.
- **The type in a selector is the Tk class,** such as `Button` or `TButton`. The id is the last part of the path: `#ok` matches `.f.ok`.
- **`!important` is not supported.** The parser drops the declaration and records a message.
- **The slices of a sheet belong to the sheet.** They are gone after its `deinit`.

## Test it

```sh
zig build test -Dtest-filter="css:"       # the tokenizer and the parser, also with random input
zig build test -Dtest-filter="select:"    # matching and the order of the rules
zig build test -Dtest-filter="style:"     # the commands and the computed style
```

The tests are in [../tests/css.zig](../tests/css.zig) and [../tests/style.zig](../tests/style.zig).

## Read more

- [Styling and themes](https://beetlebug.org/ztk/styling/): each selector and property for users.
- [docs/dev/css-layout.md](../../docs/dev/css-layout.md): flex and grid.
