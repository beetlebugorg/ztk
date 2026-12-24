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
ztk::keyboard configure ?-mode auto|on|off? ?-languages LIST? ?-form FORM? ?-split BOOLEAN? ?-maxwidth PIXELS? ?-anchor center|left|right? ?-strip BOOLEAN? ?-haptics BOOLEAN? ?-command SCRIPT?
ztk::keyboard field PATHNAME ?-inputtype text|number|email|url|position?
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
| `configure -languages` | list | the language of the locale | The languages of the globe key, in its order. With one language there is no globe key, and the space bar takes its room. |
| `configure -form` | `auto`, `phone`, `phone-landscape`, `tablet`, or `tablet-landscape` | `auto` | The form of the keys. `auto` follows the size of the window: see [Forms](#forms). |
| `configure -split` | boolean | `0` | With `1`, the tablet form in portrait has a gap in the middle of each row, for two thumbs. |
| `configure -maxwidth` | integer | `0` | The most width of the keyboard in pixels. With `0` or a width of the window or less, the keyboard fills the width. On a wide screen, a tap beside a narrower keyboard goes to the app. |
| `configure -anchor` | `center`, `left`, or `right` | `center` | The place of a keyboard narrower than the window. |
| `configure -strip` | boolean | `0` | With `1`, a strip 34 pixels high at the top of the keyboard shows the last 8 texts typed since the keyboard showed, the newest at the right. The keyboard and its inset are 34 pixels higher. |
| `configure -haptics` | boolean | `0` | With `1`, each sent key plays the light haptic of `ztcl::device haptic` through the device host of the embedder. With no device host, as in the default build and the headless backend, it plays no haptic. |
| `configure -command` | script | empty | A command prefix that runs for each sent key with one more word: the text of a character key, or the name of a special key, such as `backspace`. An app can play a sound or a haptic from it. An error goes to `bgerror`. |
| `field PATHNAME ?-inputtype TYPE?` | subcommand | `text` | Sets the kind of text of a field, and gives it. `number` shows the digits only, `email` puts `@` and `.` in the bottom row, and `url` puts `/`, `.`, and `.com` there. `position` has a page for a position on the earth: the digits, `N`, `S`, `E`, `W`, `°`, `'`, `"`, `-`, a period, a comma, and a space. Its key `ABC` goes to the letters. A spinbox with no `-values` is `number` by default. |
| `show ?-layout NAME?` | subcommand | | Shows the keyboard now, with the layout of the language `NAME`. |
| `hide` | subcommand | | Hides the keyboard. |
| `state` | subcommand | | Gives a dict: `visible` (0 or 1), `language`, `level` (`base`, `shift`, or `caps`), `height` in pixels, `form`, `page` (`letters`, `123`, `#+=`, `digits`, or `position`), and `field`. |
| `language ?NAME?` | subcommand | | Gives the language, or sets it to `NAME`. |
| `emoji open`, `emoji close` | subcommand | | Opens the emoji picker in the place of the keys, or goes back to the keys. The keyboard must show. |
| `emoji state` | subcommand | | Gives a dict: `open` and `search` (0 or 1), `query` (the text of the search field), `scroll` in pixels, and `recent`, the list of the recent emoji, the newest first. |
| `emoji groups` | subcommand | | Gives the names of the groups of the picker. |
| `emoji search QUERY` | subcommand | | Gives each emoji whose CLDR name matches `QUERY`, as the search field of the picker does. |

The layouts are `en-US`, `en-GB`, `de`, `fr`, `es`, `it`, `pt`, `pt-BR`, `nl`, `sv`, `da`, `nb`, `fi`, `is`, `pl`, `cs`, `sk`, `hu`, `ro`, `hr`, `tr`, `ru`, `uk`, `bg`, `sr`, `el`, `ja` (romaji: the small letters give hiragana as they are typed; the words of the reading from a list of common words, its katakana, and its hiragana show in a row over the keys, and a tap on one or space for the first puts it in the place of the reading; a final n stays a letter until the next key, and nn gives ん), `zh` (pinyin: the small letters make a reading, the Chinese characters of its first syllable show in a row over the keys, and a tap on one or space for the first puts it in the place of that syllable; Return keeps the letters; the table has the 3500 common characters of Unihan, see [Unihan pinyin data](../references/unihan-pinyin.md)), `ko` (the two-set layout: the jamo of the keys join into hangul syllables as they are typed, and backspace removes the last jamo of a syllable), `hi` (Devanagari, InScript: the vowel signs on the base level and the vowels on the shift level), and the right-to-left `he` and `ar`. A name of a locale, such as `de_AT.UTF-8`, selects the layout of its language. The first language is the one of `msgcat::mclocale`, else of `LANG`, else `en-US`.

![The form above the keyboard of uk, with the Cyrillic letters ї, і, and є, and the globe key УК](../site/shots/keyboard-uk-light.png)

The layout `uk` in a web page.

![The form above the keyboard of he, with ק at the left of its first row and the backspace key at the right](../site/shots/keyboard-he-light.png)

The layout `he` in a web page. A right-to-left layout lists the keys of each row from the right, and its bottom row keeps return at the right.

![A field with the text नम above the keyboard of hi, with the vowel signs at the left of the first two rows and the consonants at the right](../site/shots/keyboard-hi-light.png)

The layout `hi` in a window on Windows: the vowel signs and the common consonants of InScript on the base level.

![A field with the text 한국 above the keyboard of ko, with the consonants of hangul at the left and the vowels at the right](../site/shots/keyboard-ko-light.png)

The layout `ko` after the keys ㅎ ㅏ ㄴ ㄱ ㅜ ㄱ: 한 is done, and 국 composes until the next key.

![A field with the reading zhong above the keyboard of zh, with the candidates 中 种 重 众 in a row over the letters](../site/shots/keyboard-zh-light.png)

The layout `zh` with the reading `zhong` and its candidates. A tap on one puts it in the place of the reading.

![A field with the reading にほんご above the keyboard of ja, with the candidates 日本語, ニホンゴ, and にほんご in a row over the letters](../site/shots/keyboard-ja-light.png)

The layout `ja` after the keys n i h o n g o: the reading shows in hiragana, and the row has its word, its katakana, and its hiragana.

A key of a character types it in the field with the focus, as a key of a real keyboard does: the bindings and the validation of the field see it. The globe key goes to the next language of `-languages`. A press of 500 ms on a key shows its variants, such as `é è ê ë` on `e`, and a release on a variant types it. A capital has the capitals of these variants, such as `É È Ê Ë` on `E`. The layouts `fr` and `es` have dead keys: `^` then `e` types `ê`, and `^` then `E` types `Ê`. The window moves its content up, so the field with the focus stays above the keyboard.

The emoji key, next to the space bar, opens the emoji picker in the place of the keys. The picker has the emoji of Unicode 17.0 in the groups of Unicode (smileys and emotion, people and body, animals and nature, food and drink, travel and places, activities, objects, symbols, and flags), after a section of the 32 emoji used most recently. The grid scrolls by a drag of the finger and by the wheel, and a tab of the bar under it scrolls to its group. A tap types the emoji in the field as one commit. A press of 500 ms on an emoji with skin tones shows the emoji and its five tones above it, and a release on one types it. The search key gives a field and letters: an emoji matches when each word of the field starts a word of its CLDR short name, such as `red heart` for ❤️. The key ABC goes back to the letters. On a system whose fonts have no emoji there is no emoji key. The emoji table comes from the Unicode file `emoji-test.txt` at build time, in the program, with no download. The recent list stays in the memory of the app and goes when the app ends: the default build keeps no data on the host. An app that wants the list saved can give its own store through a hook later.

![The emoji picker in the place of the keys: a row of three recent emoji, the grid of the smileys, and a bar with the key ABC, a tab for the recent emoji and for each group, a search key, and backspace](../site/shots/keyboard-emoji-headless-light.png)

![The search view of the picker: the field with the text heart, the emoji with heart in the name, and the letters](../site/shots/keyboard-emoji-search-headless-light.png)

The headless backend of ztk, from `tools/keyboard-emoji-shots.tcl`.

### Forms

The keys follow the width and the height of the window, and change when the window turns or changes its size. A window with a short side of less than 600 logical pixels has a phone form, else a tablet form. A window at least as high as it is wide is in portrait.

| Form | Window | Keys |
|---|---|---|
| `phone` | short side under 600, portrait | 10 keys a row, 50 pixels high, as wide as a finger. A row with fewer keys is in the middle. |
| `phone-landscape` | short side under 600, landscape | The same rows, wider and 38 pixels high, so the layer takes less of the height. |
| `tablet` | short side of 600 or more, portrait | The number row on top of the letters, keys 60 pixels high for two thumbs, and with `-split 1` a gap in the middle of each row. |
| `tablet-landscape` | short side of 600 or more, landscape | Each row over the full width, 48 pixels high. |

![A phone in portrait: a sign-in form above a keyboard of four rows, q to p, a to l in the middle, shift z to m backspace, and 123, EN, the emoji key, the space bar, and return](../site/shots/keyboard-phone-light.png)

![The same phone keyboard in the dark theme](../site/shots/keyboard-phone-dark.png)

![A phone in landscape: the same four rows, with wider and lower keys](../site/shots/keyboard-phone-landscape-light.png)

![A tablet in portrait: a number row 1 to 0 above the letters, with large keys](../site/shots/keyboard-tablet-light.png)

![The tablet in portrait with -split 1: each row has a gap in the middle](../site/shots/keyboard-tablet-split-light.png)

![A tablet in landscape: four rows over the full width](../site/shots/keyboard-tablet-landscape-light.png)

The pictures come from `zig-out/bin/ztk --headless --allow file,channels tools/keyboard-shots.tcl`, with `ztk::snapshot` and the touches of `ztk::inject`.

### Pages and fields

The key `123` shows the digits and the common symbols, and `#+=` on that page shows more symbols. `ABC` goes back to the letters. A tap of shift types one capital letter. Two taps of shift within 400 ms lock the capitals, and a third tap unlocks them.

![The page 123: the digits 1 to 0, the symbols - / : ; ( ) $ & @ and a quote, a key #+=, and . , ? ! ' and backspace](../site/shots/keyboard-phone-123-light.png)

![The page #+=: brackets, braces, # % ^ * + =, _ \ | ~ < > € £ ¥ •, and a key 123](../site/shots/keyboard-phone-symbols-light.png)

![The keys of an email field: the bottom row has @ and . beside the space bar](../site/shots/keyboard-phone-email-light.png)

![The keys of a position: a row of the digits, a row of N, S, E, W, and the marks, and a row with a period and a comma beside the space bar](../site/shots/keyboard-phone-position-light.png)

The keys of a field with `-inputtype position`, for a text such as `38°58.3'N, 76°27.7'W`.

### Answers to a press

A pressed key changes its color in the frame of the touch, and keeps its size. A pressed letter shows a popup with its character above the key and on the side away from the thumb that pressed it: to the right for a key in the left half of the window, to the left for a key in the right half. The popup shows the text that goes in: the case of the level, and after a dead key, the joined character, such as `ê` after `^` on `e`. After the release the popup stays 150 ms and fades, and the outline of the sent key flashes for 120 ms. While the focus is in a field with a `-show` that is not empty, such as a password `entry` or `ttk::entry`, the keyboard shows no letter: no popup, no text in the strip, and no hit areas of likely letters.

![A finger on s, in the left half of the phone keyboard: the key is darker, and the popup with s is above the key and to its right](../site/shots/keyboard-popup-left-light.png)

![A finger on o, in the right half: the popup with o is above the key and to its left](../site/shots/keyboard-popup-right-light.png)

A finger that lands on the wrong key slides to the right key before the release. The pressed key and the popup follow the finger, and only the key under the finger at the release types its character.

![An animation: the field holds Hi Ma, a finger lands on f, slides to g, and releases; g goes into the field, the outline of g flashes, and the popup of g fades](../site/shots/keyboard-slide-light.png)

With `-strip 1`, the strip at the top of the keyboard shows the last texts typed, in large type, so the eye stays on the keys. A space shows as an open box.

![The strip over the keys shows see, an open box, and you, while the finger presses t](../site/shots/keyboard-strip-light.png)

![The same strip in the dark theme, after the release of t](../site/shots/keyboard-strip-dark.png)

The layouts `en-US` and `en-GB` have a table of the letters most likely after each letter, and at the start of a word. The touch area of a likely letter grows by a fifth of the width of the key on each side, and by an eighth of its height. The keys on the screen stay the same. The table is fixed, and the text before the cursor selects its entry, so a touch at one point types the same key after the same text. The other layouts have no table.

![The keys after the text q, each with the outline of its touch area: the area of u is red and larger than the key, and it covers a part of y and i](../site/shots/keyboard-hits-light.png)

A press of 300 ms on the space bar, then a slide, moves the cursor: one character for each 12 pixels across, and one line for each height of a key up or down. The space bar shows two arrows. The release types no space.

![The space bar shows two arrows while the finger moves it, and the cursor of the field see you soon is before soon](../site/shots/keyboard-cursor-light.png)

Backspace deletes one character at the press. Held, it deletes a character each 100 ms from 500 ms after the press, and from 1 s a whole word each 250 ms. Its release sends no key. A slide to correct is for the other keys: a finger on backspace stays on it, and a finger on another key does not slide onto it.

![An animation: backspace is held on the text see you soon again; the letters of again go one by one, then soon and you go a word at a time](../site/shots/keyboard-backspace-light.png)

The pictures of this part come from `zig-out/bin/ztk --headless --allow file,channels tools/keyboard-feedback-shots.tcl`.

![A finger on g of the phone form: a popup above the key shows g, and the key is darker](../site/shots/keyboard-popup-phone-light.png)

![A finger on g of the tablet form: the popup shows g above the key](../site/shots/keyboard-popup-tablet-light.png)

A press of 500 ms on a key with variants shows them in a row above the key. The variant under the finger is marked, and a release types it.

![A long press on e: the row é è ê ë above the key, with é marked under the finger](../site/shots/keyboard-variants-light.png)

The shift key has three states.

![Shift off: the letters are small](../site/shots/keyboard-shift-off-light.png)

![Shift on for one letter: the shift key is marked and the letters are capitals](../site/shots/keyboard-shift-once-light.png)

![Caps lock: the shift key shows the caps lock sign on a darker key, and the letters are capitals](../site/shots/keyboard-shift-caps-light.png)

A pressed special key is darker until the release.

![Backspace pressed, which deletes the character before the cursor, light theme](../site/shots/keyboard-press-backspace-light.png)

![Backspace pressed, dark theme](../site/shots/keyboard-press-backspace-dark.png)

![Return pressed, which sends the key Return to the field, light theme](../site/shots/keyboard-press-return-light.png)

![Return pressed, dark theme](../site/shots/keyboard-press-return-dark.png)

![The globe key EN pressed, which goes to the next language, light theme](../site/shots/keyboard-press-globe-light.png)

![The globe key pressed, dark theme](../site/shots/keyboard-press-globe-dark.png)

![The word hello typed key by key on the phone form: the popup of each letter shows above it while it is pressed](../site/shots/keyboard-typing-light.png)

### Events

When the keyboard shows, the toplevel of its window gets the virtual event `<<KeyboardShown>>`, with the height of the keyboard in logical pixels in `%d`. When it hides, the toplevel gets `<<KeyboardHidden>>` with `%d` 0. A screen can make room for the keys with them:

```tcl
bind . <<KeyboardShown>> {.form configure -pady [list 0 %d]}
bind . <<KeyboardHidden>> {.form configure -pady 0}
```

## Return value

`state` and `emoji state` give a dict, `emoji groups` and `emoji search` give a list, `language` gives the name of the language, and `field` gives the kind of the field. The other subcommands give an empty string.

## Errors

| Error | When |
|---|---|
| `no layout for language "X"` | `language`, `show -layout`, or `-languages` names a language with no layout. |
| `bad mode "X": must be auto, on, or off` | A wrong value of `-mode`. |
| `bad form "X": must be auto, phone, phone-landscape, tablet, or tablet-landscape` | A wrong value of `-form`. |
| `bad input type "X": must be text, number, email, url, or position` | A wrong value of `field -inputtype`. |
| `bad window path name "X"` | `field` names no widget. |
| `bad option "X": must be -anchor, -command, -form, -haptics, -languages, -maxwidth, -mode, -split, or -strip` | A wrong option of `configure`. |
| `bad anchor "X": must be center, left, or right` | A wrong value of `-anchor`. |
| `the keyboard does not show` | `emoji open` while the keyboard is hidden. |
| `bad option "X": must be configure, emoji, field, hide, language, show, or state` | Another subcommand. |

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
