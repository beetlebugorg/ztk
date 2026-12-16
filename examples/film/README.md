# ztk film

A 60-second film of concept apps: a music player, a beat studio, a video
editor, a game, a word processor, a vector editor, a Raspberry Pi home
panel, two phone apps, a dashboard, a chat app, a photo editor, and a
finale of 3,000 canvas items. Every app is a mock-up: it looks real and
only plays a demo. Each is drawn live by ztk on a canvas, from Tcl, and
the music is made by `ztcl::audio`.

Run it:

    ztk --allow audio main.tcl

Render the soundtrack to a file, with no sound device:

    ztk --headless --allow audio soundtrack.tcl music.wav

## How it is put together

- `main.tcl` makes the window, the stage, the title cards, and the
  timeline. The timeline is a list of start time, card word, card
  color, and scene proc. Change it to make your own film.
- `lib/draw.tcl` has the helpers the scenes share: `hsv` and `mix` for
  color, `rrect` for rounded rectangles, `shadow`, `vgrad` and `hgrad`
  for gradients, and `icon` for small vector icons.
- `lib/music.tcl` is the synthwave bed: `musicBar N T` plays bar N at
  T ms, built from `tn`, a cached tone, and `piano`.
- `scenes/NN-name.tcl` holds one app each. A scene proc calls `stage`
  for a clean canvas, draws the app, and starts an animation proc that
  reschedules itself with `later`, which stops when the next scene
  starts.

To lift one app into your own program, copy its scene file and
`lib/draw.tcl`, make a canvas named `.c`, and call the scene proc.

Names, people, and data in the apps are fictional.
