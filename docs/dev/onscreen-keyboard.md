# On-screen keyboard

The plan for a keyboard that ztk draws in the window of the app
(ztk#717). The direct backend of Linux draws on the framebuffer with no
compositor, so a kiosk on it has no keyboard of the system. An HMI on a
touch panel needs one.

## Turn it on

- The option `-keyboard auto|on|off` of the app, and the command
  `ztk::keyboard`, turn it on. `auto` is the default: on for the direct
  backend, off for the other backends. On Wayland with a system keyboard,
  on Android, and on iOS, the system keyboard stays the default.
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

## Layouts

- Built in: letters (QWERTY), numbers and symbols, and a number pad.
- A number pad is the default for a spinbox and for an entry with
  `-inputmode numeric`. A script selects the layout of a field with
  `ztk::keyboard layout WIDGET NAME`.
- `ztk::keyboard define NAME ROWS` adds a layout: a list of rows, each a
  list of keys. A key is a character, or a name of a special key
  (`Shift`, `BackSpace`, `Return`, `space`, `layout:NAME`). A language
  adds its layout this way.

## Keys

- A press of a key goes through `App.handleEvent` as a `.key` event, and
  text goes as a `.commit` event: the same path as a key of a real
  keyboard, and the same as `ztk::inject`. Bindings, validation, and the
  tests of `event generate` see no difference.
- Keys are at least 48 by 48 logical pixels. A held key repeats after
  500 ms, every 50 ms. A pressed key shows a mark above the finger.
  Colors and font come from the theme of the app.

## Tests and docs

- Unit tests: a touch with `ztk::inject` at the position of each key of
  each layout types its character in an entry. Show on focus, hide on
  focus out, the inset, and key repeat each have a test.
- A picture of each layout for the docs, from a headless run.
- An example app: a small HMI screen with a number field and a text
  field, for the direct backend and a touch panel.

## Order of work

1. The layer, the letters layout, show and hide on focus, keys through
   `handleEvent`.
2. The inset and the scroll to the field.
3. The number pad, the symbols, `define`, and the layout of a field.
4. Key repeat and the mark of the pressed key.
5. The example app, the pictures, and the page of the user docs.
