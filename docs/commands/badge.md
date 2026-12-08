# `ztk::badge`

Makes a badge: a short label in a pill that states a fact, such as "New" or "Restart to apply".

## Synopsis

```tcl
ztk::badge PATHNAME ?OPTION VALUE ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `PATHNAME` | window path | | The path of the new badge. |
| `-text` | text | | The text. Keep it to 3 words or less. |
| `-textvariable` | variable | | A global variable that holds the text, as for a label. |
| `-tone` | `neutral`, `accent`, `warning`, or `danger` | `neutral` | The colors of the badge. The tone is a style class: a sheet selects `Badge.warning`. |
| `-font` | font | `TkDefaultFont` | The font. A sheet can change it. |
| `-foreground`, `-fg` | color | from the style | The color of the text. |
| `-background`, `-bg` | color | from the style | The fill. |
| `-cursor` | cursor | | The cursor over the badge. |
| `-takefocus` | text | `0` | A badge takes no focus. |

A badge has no action. Its size is its text and the padding of its style, on one line. The class of the widget is `Badge`. The modern theme draws a pill with a 1 px border; the classic theme draws a box in the colors of `wish`.

A sheet styles a badge by its class and tone:

```css
Badge { border-radius: 999px; padding: 1px 8px; font-weight: 600; }
Badge.warning { background-color: var(--warning); }
```

The badge is a kind of the native API, in each language:


| Language | Name |
|---|---|
| Zig | `ztk.Badge`, with the options struct of the kind |
| C | `ztk_badge_options` and the `ztk_badge_*` functions of `ztk/badge.h` |
| Go | `BadgeOptions` and the methods of `Badge` |
| Rust | `ztk::widgets::Badge` and `BadgeOptions` |

## Return value

The path name of the badge.

## Errors

| Error | When |
|---|---|
| `bad tone "X": must be neutral, accent, warning, or danger` | `-tone` has another value. |
| `unknown option "-X"` | An unknown option. |

## Platforms

All platforms: Windows, macOS, Linux, the web, iOS, Android, and headless.

## Example

```tcl
ztk::badge .new -text New -tone accent
ztk::badge .restart -text "Restart to apply" -tone warning
pack .new .restart -side left -padx 6 -pady 12
```

## See also

- [`ztk::class`](class.md)
- [`ztk::style`](style.md)
