# Design: Ember

Ember is the design of ztk. It is the default look on each desktop, on phones, and on the web.

Ember has warm paper behind white controls, a 1 px line in the color of the text, a shade under each control, and a folder tab on each panel. The accent, ember, marks focus, checks, and the selection. The default button of a view is green, and a button with the class `danger` is red. Dark mode keeps the same parts and the same sizes.

[![A settings window in Ember: tabs, fields, check boxes, radio buttons, and buttons.](https://beetlebug.org/ztk/design/guide/hero-light.png)](https://beetlebug.org/ztk/design/guide/guide-letter.html)

## The guide

- [The Ember guide](https://beetlebug.org/ztk/design/guide/guide-letter.html): one page for each foundation (the palette, the type, the sizes, the shades) and one page for each widget, with each state in light and dark, its measured sizes, and its rules.
- [The guide as a PDF, letter size](https://beetlebug.org/ztk/design/guide/ember-guide-letter.pdf), for print.
- [The wall poster](https://beetlebug.org/ztk/design/guide/guide-poster.html) ([PDF](https://beetlebug.org/ztk/design/guide/ember-guide-poster.pdf)): all of the guide on one page, at one scale.

## The tokens

Each color, space, radius, and line of Ember is a token. A widget names tokens and never a raw value.

- [`ember.tokens.json`](https://beetlebug.org/ztk/design/guide/ember.tokens.json): the tokens in the format of the Design Tokens Community Group, for design tools.
- [`ember.spec.json`](https://beetlebug.org/ztk/design/guide/ember.spec.json): the widgets, their states, their rules, and the result of each rule.

## How the guide is made

One spec, `tools/guide/spec.tcl`, gives the theme `src/themes/ember.css`, the palette of this site, the pictures, and the guide. The pictures come from ztk itself, with `ztk --headless`. The rules of Ember are code (`tools/guide/check.tcl`): a change that breaks a rule stops the build of the guide and names the values that break it. The site builds the guide again at each build, so the guide shows the widgets as this release draws them.

To use Ember in a script, or to change it with CSS, see [Styling and themes](styling.md).

## License and sources

Ember is the own design of ztk: no other design system is its source. Its parts have these licenses:

- The theme, `src/themes/ember.css`, and the tools of the guide, `tools/guide/`, are code of ztk, under the BSD-2-Clause license of the repository.
- The guide, its PDFs, its pictures, and the files `ember.tokens.json` and `ember.spec.json` are under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). You can copy, change, and use them in commercial work. Give credit to ztk (beetlebug.org/ztk) with a link to this page.
- The guide uses IBM Plex Sans 5.2.8 by IBM, from the npm package `@fontsource/ibm-plex-sans`, and JetBrains Mono by JetBrains, from `assets/fonts/` of ztk. Both fonts are under the SIL Open Font License 1.1.
