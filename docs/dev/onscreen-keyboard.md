# On-screen keyboard

The plan for a keyboard that ztk draws in the window of the app
(ztk#717). The direct backend of Linux draws on the framebuffer with no
compositor, so a kiosk on it has no keyboard of the system. An HMI on a
touch panel needs one.

## Turn it on

- The option `-keyboard auto|on|off` of the app, and the command
  `ztk::keyboard`, turn it on. `auto` is the default: on for the direct
  backend and on a TclOS board, off for the other backends. On Wayland with a system keyboard,
  on Android, and on iOS, the system keyboard stays the default.
- `-keyboard on -languages {en de fr}` sets the list of languages.
- `ztk::keyboard show ?-layout NAME?`, `ztk::keyboard hide`, and
  `ztk::keyboard state` let a script show it and hide it.
- With the keyboard on, it shows when an entry, a spinbox, a combobox, or
  a text widget gets the focus, and it hides when the focus leaves. The
  hook is `textinput.sync` (`src/textinput.zig`): it already finds the
  text widgets and calls `Platform.textInput` with the rectangle of the
  field. With no keyboard of the platform, the call shows the built-in keyboard.

## Place in the window

- The keyboard is a layer at the bottom of the window, above the widgets
  of the app. It is no widget of the tree of the app, so `winfo children`
  and the focus order stay the same.
- When it shows, the app gets a bottom inset with its height, the same
  event as the soft keyboard of Android (`.insets`). The content moves
  up, or scrolls, so the field with the focus stays visible.

## Languages and layouts

- A layout is data: one record for each language, all in one format.
  The letters layout of English is one record of the table, with no
  special case in the code. A record has:
  - `name`, such as `en-US`, and the name to show on the globe key;
  - `dir`, `ltr` or `rtl`;
  - `rows`: for each level (base, shift, and symbols) a list of rows,
    each a list of keys;
  - `variants`: for each key, the list of characters of a long press,
    such as `e` to `é è ê ë`;
  - `dead`: the dead keys of the layout and the table of each, such as
    `^` then `e` to `ê`. A record lists the small letters of the two,
    and the capitals come from them at compile time;
  - `case`: `script` (the case rules of Unicode for the script) or
    `none` (a script with no case).
- Step 1 ships en-US (QWERTY), de (QWERTZ), fr (AZERTY), es, a Nordic
  layout, ru (Cyrillic), and el (Greek). The format holds he and ar
  (right to left), which ship in a later step: a `rtl` layout puts its
  keys from right to left, and the text widget orders the text.
- The number pad and the symbols are records of the same table.
- `ztk::keyboard define NAME RECORD` adds a layout from a script.
- The default language follows the locale: `msgcat::mclocale`, else
  `LANG`. `-languages` sets the list. A globe key goes to the next
  language of the list, and a list with one language has no globe key. `ztk::keyboard language ?NAME?` reads or sets
  the language.
- A number pad is the default for a spinbox and for an entry with
  `-inputmode numeric`. `ztk::keyboard layout WIDGET NAME` selects the
  layout of a field.

## Keys

- A press of a special key (`BackSpace`, `Return`, the arrows) goes
  through `App.handleEvent` as a `.key` event. A press of a character
  goes as a `.commit` event with its text, so each Unicode character
  works. This is the path of a real keyboard and of `ztk::inject`:
  bindings, validation, and the tests of `event generate` see no
  difference.
- A long press shows the variants of the key above the finger. A slide
  to a variant and a release types it.
- Shift and caps lock follow the case rules of the script of the layout
  (Unicode case mapping), such as `ß` and the final sigma `ς` of
  Greek.
- Keys are at least 48 by 48 logical pixels. A held key repeats after
  500 ms, every 50 ms. A pressed key shows a mark above the finger.
  Colors and font come from the theme of the app.

## Emoji

The emoji key of the bottom row opens a picker in the place of the keys
(ztk#2430, `src/osk/emoji.zig`). `tools/emoji-gen` writes its table at
build time from `assets/unicode/emoji-test.txt` of Unicode: the groups
but `Component`, the fully-qualified emoji in the order of the file, the
CLDR short name of each, and the five skin tones of a base. The grid
shows the recent emoji, then each group, and scrolls by a drag and by the
wheel. A tab of the bar scrolls to a group. The search view has a field,
its results, and letters that type into the field. A long press on an
emoji with tones shows the tones. Each emoji goes to the field as one
`.commit` event.

## Forms and pages (ztk#2429)

- The form follows the window: a short side under 600 logical pixels
  is a phone, else a tablet; portrait when the window is at least as
  high as it is wide. `-form` sets it. A resize sends a new inset.
- The phone has keys of one width in each row, a shorter row in the
  middle; in landscape the keys are lower. The tablet in portrait adds
  the number row, has keys 60 high, and `-split 1` puts a gap in each
  row. The tablet in landscape is the form of step 1.
- The layer has one height for each form; a page with fewer rows has
  higher keys, so the inset does not change with the page.
- The pages `123`, `#+=`, and the digits are records of `layouts.zig`.
  `ztk::keyboard field W -inputtype T` sets the kind of a field; a
  spinbox with no `-values` is a number.
- Two taps of shift within 400 ms lock the capitals. A pressed
  character shows a popup above the finger.

## Answers to a press (ztk#2432)

- The pressed key changes its color in the frame of the touch. The
  popup sits above the key, three quarters of a key to the side away
  from the thumb (the half of the window of the key gives the thumb),
  and shows the text that goes in, with a waiting dead key joined.
- A slide changes the pressed key; the key under the finger at the
  release goes in. A release outside each key types no text.
- After the release the popup stays 150 ms and fades, and the outline
  of the sent key flashes for 120 ms. `tick` (from `App.frame`) ends
  them and runs the other timed parts.
- `-strip 1` adds a strip of 34 pixels with the last 8 texts typed. It
  is off by default, so the inset and the pictures of the other
  platforms stay the same.
- Hit areas: each key has its box and half the room to the next key. A
  layout record with `pairs` (en-US and en-GB) grows the area of the
  letters likely after the character before the cursor (`focus`, then
  the text of the field up to the cursor). The table is fixed, so the
  result depends only on the text and the point.
- The space bar after 300 ms sends `Left`, `Right`, `Up`, and `Down` for
  the slide. Backspace sends `BackSpace` at the press, then each 100 ms
  from 500 ms, and from 1 s the characters of the last word each 250 ms.
  A slide does not change a press of backspace, and a slide from another
  key does not reach it.
- `-haptics 1` calls the `haptic` function of the device host of ztcl
  (`it.hosts.device`), which only an embedder or a platform with
  haptics sets. `-command` runs a script for each sent key, for a sound
  or a haptic of the app.
- `src/tests/keyboard_feedback.tcl` checks each part with `ztk::inject`
  and `ztk::clock`, and each layout. `tools/keyboard-feedback-shots.tcl`
  makes the pictures.

## Input methods

Chinese, Japanese, Korean, and other languages that need an input method
come in a later step. An input method is between the keys and the
field: its keys send `.preedit` events with the composition text, as a
system input method does (`src/textinput.zig`), and the choice of a
candidate sends `.commit`. A layout record names its input method with
a field `ime`. The design of step 1 leaves room for this: the keys send
text events, never edits of the field.

## Tests and docs

- For each shipped layout, a touch with `ztk::inject` at the position of
  each key types its character in an entry, at each level, and each
  long-press variant types its character.
- Show on focus, hide on focus out, the inset, the globe key, the
  language from the locale, dead keys, and key repeat each have a test.
- A picture of each layout for the docs, from a headless run.
- An example app: a small HMI screen with a number field and a text
  field, for the direct backend and a touch panel.

## Order of work

1. The layer, the format of a layout record, the seven layouts, the
   globe key, long press, dead keys, case, show and hide on focus, keys
   through `handleEvent`.
2. The inset and the scroll to the field.
3. The number pad, the symbols, `define`, and the layout of a field.
4. Key repeat and the mark of the pressed key.
5. The example app, the pictures, and the page of the user docs.
6. he and ar; then input methods.
