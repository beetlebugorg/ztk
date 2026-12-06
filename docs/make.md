# Make a widget

Type a request in English, such as "a red button that says Stop" or "a slider called Volume with a label Loud above it". The box below gives the ztk code and draws the widget. Press Enter to light the widget.

```make-widget
make me a blue button with the word Action and the words foobar underneath
```

The search field at the top does the same: type a request there, and the first result is "Make: ..." with the code and the widget.

## What it can make

- One or two widgets: a button, a label, a text field (`entry`), a checkbox (`checkbutton`), a radio button (`radiobutton`), or a slider (`scale`).
- A text, a color, a size (small, normal, or large), and bold for each widget.
- The place of the second widget: above, below, left, or right of the first.
- "two buttons" makes two widgets of the kind.

For other requests, such as three widgets or a form, it says that the request is not supported yet. It does not make a wrong widget.

A small model in the browser tags each word of the request, and a search finds the best program that the tags allow. The percent above the code is the measured accuracy of the answers with that score. The maker is the plugin "Make a widget" of [Flight Manual](https://beetlebug.org/flight-manual/guides/make-widget/).
