# The Ember guide

Ember is the design of ztk. This folder makes the theme, the rules, and the style guide of Ember from one spec.

| File | What it does |
|---|---|
| `spec.tcl` | The spec: the palettes, the sizes, and each widget with its states, rules, and behavior. Each value is a token. |
| `theme.tcl` | Writes `ember.css` from the spec. |
| `shots.tcl` | Takes a picture of each widget in each state, light and dark, with `ztk --headless`. It writes the place, the computed style, and the drawn colors of each widget. |
| `hero.tcl` | Draws the sample settings window of the cover. |
| `check.tcl` | The rules of Ember as code. Each rule reads the spec, `ember.css`, and the measured values, and gives pass or fail. |
| `build.tcl` | Builds the letter guide and the wall poster as HTML, and prints each to PDF with a headless Chromium. It fails when a picture does not fit, a section is taller than a page, or a page touches its edge. |
| `export.tcl` | Writes `ember.tokens.json` (Design Tokens Community Group format) and `ember.spec.json` (the widgets, rules, and results). |
| `run.tcl` | Runs each step in order. |

## Make the guide

```sh
zig build
zig-out/bin/ztcl --allow file,channels,exec,clock,package,env --tclsh tools/guide/run.tcl zig-out/bin/ztk
```

`ztcl` is the program of [ztcl](https://github.com/beetlebugorg/ztcl). The second argument names the Chromium program (default `chromium`). The output goes to `tools/guide/out/`:

- `ember-guide-letter.pdf`: one page for each foundation and each widget.
- `ember-guide-poster.pdf`: all of it on one wall poster. The pictures keep one scale, and the page grows to fit them.
- `ember.tokens.json` and `ember.spec.json`: the spec for other tools.

## Change the design

Change `spec.tcl` and run `run.tcl` again. A rule that fails stops the run and names the values that break it. Do not edit `ember.css` by hand: `theme.tcl` writes it.

## Fonts

The guide uses IBM Plex Sans (SIL Open Font License 1.1). `build.tcl` downloads it from the npm package `@fontsource/ibm-plex-sans` at a pinned version and checks the SHA-256 of each file. JetBrains Mono comes from `assets/fonts/`.
