# `ztk::keyboard`

Draws a keyboard on the screen, at the bottom of the window of the app, for a touch panel with no keyboard of the system.

![A form with the fields Name and Setpoint above an on-screen keyboard with the letters of en-US, a shift key, a backspace key, a key ?123, a globe key EN, a space bar, and a return key](../site/shots/keyboard-pi-light.png)

The Raspberry Pi 5 with the Touch Display 2, on the direct backend, turned to landscape.

![The same form and keyboard in a window with a title bar on a Wayland desktop](../site/shots/keyboard-wayland-light.png)

Linux, Wayland: weston, with `-mode on`.

![The same form and keyboard in the headless backend](../site/shots/keyboard-headless-light.png)

The headless backend of ztk, with `-mode on`.

![The same form and keyboard in a window with a title bar on Windows](../site/shots/keyboard-windows-light.png)

Windows 11, with `-mode on`.

![The same form and keyboard in a window with a title bar on macOS](../site/shots/keyboard-macos-light.png)

macOS, with `-mode on`.

![The same form and keyboard in a web page](../site/shots/keyboard-web-light.png)

A web page in Chrome, with `-mode on`.

![The same form and keyboard on a phone, below its status bar](../site/shots/keyboard-ios-light.png)

iOS, the iPhone 18 Pro simulator, with `-mode on`: the form keeps out of the status bar with `tk insets`.

## Synopsis

```tcl
ztk::keyboard configure ?-mode auto|on|off? ?-languages LIST?
ztk::keyboard show ?-layout NAME?
ztk::keyboard hide
ztk::keyboard state
ztk::keyboard language ?NAME?
ztk::keyboard emoji open|close|state|groups
ztk::keyboard emoji search QUERY
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `configure -mode` | `auto`, `on`, or `off` | `auto` | With `on`, the keyboard shows while an entry, a spinbox, a combobox, or a text widget has the focus, and hides when the focus leaves. `auto` is `on` on the direct backend of Linux and `off` elsewhere. |
| `configure -languages` | list | the language of the locale | The languages of the globe key, in its order. |
| `show ?-layout NAME?` | subcommand | | Shows the keyboard now, with the layout of the language `NAME`. |
| `hide` | subcommand | | Hides the keyboard. |
| `state` | subcommand | | Gives a dict: `visible` (0 or 1), `language`, `level` (`base` or `shift`), and `height` in pixels. |
| `language ?NAME?` | subcommand | | Gives the language, or sets it to `NAME`. |
| `emoji open`, `emoji close` | subcommand | | Opens the emoji picker in the place of the keys, or goes back to the keys. The keyboard must show. |
| `emoji state` | subcommand | | Gives a dict: `open` and `search` (0 or 1), `query` (the text of the search field), `scroll` in pixels, and `recent`, the list of the recent emoji, the newest first. |
| `emoji groups` | subcommand | | Gives the names of the groups of the picker. |
| `emoji search QUERY` | subcommand | | Gives each emoji whose CLDR name matches `QUERY`, as the search field of the picker does. |

The layouts are `en-US`, `en-GB`, `de`, `fr`, `es`, `it`, `pt`, `pt-BR`, `nl`, `sv`, `da`, `nb`, `fi`, `is`, `pl`, `cs`, `sk`, `hu`, `ro`, `hr`, `tr`, `ru`, `uk`, `bg`, `sr`, and `el`. A name of a locale, such as `de_AT.UTF-8`, selects the layout of its language. The first language is the one of `msgcat::mclocale`, else of `LANG`, else `en-US`.

![The form above the keyboard of uk, with the Cyrillic letters ї, і, and є, and the globe key УК](../site/shots/keyboard-uk-light.png)

The layout `uk` in a web page.

A key of a character types it in the field with the focus, as a key of a real keyboard does: the bindings and the validation of the field see it. The globe key goes to the next language of `-languages`. A press of 500 ms on a key shows its variants, such as `é è ê ë` on `e`, and a release on a variant types it. The layouts `fr` and `es` have dead keys: `^` then `e` types `ê`. The window moves its content up, so the field with the focus stays above the keyboard.

The emoji key, next to the space bar, opens the emoji picker in the place of the keys. The picker has the emoji of Unicode 17.0 in the groups of Unicode (smileys and emotion, people and body, animals and nature, food and drink, travel and places, activities, objects, symbols, and flags), after a section of the 32 emoji used most recently. The grid scrolls by a drag of the finger and by the wheel, and a tab of the bar under it scrolls to its group. A tap types the emoji in the field as one commit. A press of 500 ms on an emoji with skin tones shows the emoji and its five tones above it, and a release on one types it. The search key gives a field and letters: an emoji matches when each word of the field starts a word of its CLDR short name, such as `red heart` for ❤️. The key ABC goes back to the letters. The emoji table comes from the Unicode file `emoji-test.txt` at build time, in the program, with no download. The recent list stays in the memory of the app and goes when the app ends: the default build keeps no data on the host. An app that wants the list saved can give its own store through a hook later.

![The emoji picker in the place of the keys: a row of three recent emoji, the grid of the smileys, and a bar with the key ABC, a tab for the recent emoji and for each group, a search key, and backspace](../site/shots/keyboard-emoji-headless-light.png)

![The search view of the picker: the field with the text heart, the emoji with heart in the name, and the letters](../site/shots/keyboard-emoji-search-headless-light.png)

The headless backend of ztk, from `tools/keyboard-emoji-shots.tcl`.

## Return value

`state` and `emoji state` give a dict, `emoji groups` and `emoji search` give a list, and `language` gives the name of the language. The other subcommands give an empty string.

## Errors

| Error | When |
|---|---|
| `no layout for language "X"` | `language`, `show -layout`, or `-languages` names a language with no layout. |
| `bad mode "X": must be auto, on, or off` | A wrong value of `-mode`. |
| `bad option "X": must be -languages or -mode` | A wrong option of `configure`. |
| `the keyboard does not show` | `emoji open` while the keyboard is hidden. |
| `bad option "X": must be configure, emoji, hide, language, show, or state` | Another subcommand. |

## Platforms

| Platform | Works |
|---|---|
| Linux, direct | Yes, on by default |
| Windows | Untested; it needs `-mode on` |
| macOS | Untested; it needs `-mode on` |
| Linux, Wayland | Untested; it needs `-mode on` |
| Linux, X11 | Untested; it needs `-mode on` |
| Web | Untested; it needs `-mode on` |
| iOS, Android | Untested; it needs `-mode on`, and the keyboard of the system is the default |
| Headless | Yes, with `-mode on` |

## Example

```tcl
entry .e
pack .e
ztk::keyboard configure -mode on -languages {en-US de}
ztk::keyboard language de
focus -force .e
update
puts [dict get [ztk::keyboard state] visible]
puts [ztk::keyboard language]
```

```text
1
de
```

## See also

- [`entry`](../widgets/entry.md)
- [`ztk::inject`](inject.md)
