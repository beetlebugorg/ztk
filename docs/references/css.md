# CSS

The style system of ztk is a subset of CSS. ztk has its own parser and its own cascade. It has no code of a browser or of a CSS library.

Each specification is a W3C document. https://www.w3.org/Style/CSS/

**License:** W3C Document License for the text. ztk uses the rules and has no copy of the text.

| Specification | How ztk uses it |
|---|---|
| CSS Syntax Module Level 3 | The token rules and the error recovery of the parser |
| Selectors Level 4 | Type, id, and class selectors, the two combinators, the pseudo-classes, and the specificity |
| CSS Cascading and Inheritance Level 4 | The order of origins, specificity, and position; inheritance; `inherit` and `initial` |
| CSS Custom Properties for Cascading Variables Level 1 | `--name`, `var()`, fallbacks, and cycles |
| CSS Color Module Level 4 | The color forms and the table of 148 named colors |
| CSS Backgrounds and Borders Module Level 3 | `background-color`, `border`, `border-radius`, `box-shadow` |
| CSS Images Module Level 3 | `linear-gradient` and its angle and length rule |
| CSS Values and Units Module Level 3 | `px`, `pt`, `em`, `rem`, and percentages |
| CSS Transitions Level 1 | `transition` with the property list, the duration, the timing function, and the delay; a change during a transition starts from the shown value |
| CSS Transforms Module Level 1 and Level 2 | `transform` with `translate`, `translateX`, `translateY`, `scale`, `scaleX`, `scaleY`, `rotate`, `skew`, `skewX`, `skewY`, and `matrix`; `transform-origin`; the properties `translate`, `scale`, and `rotate`; the order of the three and `transform` about the origin |
| CSS Animations Level 1 | `@keyframes`, `animation`, the count, the direction, and the fill mode |
| CSS Easing Functions Level 1 | `linear`, `ease`, `ease-in`, `ease-out`, `ease-in-out`, `cubic-bezier()`, and `steps()` with its jump positions |
| The damped harmonic oscillator of classical mechanics | The closed form of the motion of `spring()`, a ztk timing function that CSS does not have |
| CSS Flexible Box Layout Module Level 1 | The `flex` geometry manager and the flex properties: the order, the lines, the flexible lengths of section 9.7 with the freeze loop, the cross sizes, and the alignment. `src/flex_solve.zig` is new code from the text of the specification |
| CSS Box Sizing Module Level 4, sections 4.1 and 4.2 | `aspect-ratio`: the values, a ratio with a 0, and the size of one axis from the other. With CSS Flexible Box Layout Level 1, section 9.2 step 3B, and CSS Grid Layout Level 1, section 6.2. The automatic minimum size of section 4.3 is not in ztk |
| CSS Conditional Rules Module Level 5, sections 5 and 6 | `@container` with a name and the size features, `container-type`, `container-name`, `container`, and the choice of the container |
| CSS Containment Module Level 2, section 3.1, and Level 3, section 3.1 | The size containment and the inline-size containment of a container |
| CSS Fonts Module Level 4 | `@font-face` with `font-family`, `src` with `url()` and `format()`, `font-weight`, and `font-style`; `font-style` in a rule; `font-variant-numeric` with `tabular-nums` and `proportional-nums` |
| CSS Box Alignment Module Level 3 | `gap`, `row-gap`, `column-gap`, and the keywords `start` and `end` |
| Media Queries Level 4, sections 4.1 and 4.2 | `min-width`, `max-width`, `min-height`, and `max-height` of the window |
| Media Queries Level 5 | `prefers-color-scheme` |
| WCAG 2 | The contrast ratio of the scene checks |

The state names of `ttk` are from the manual page `ttk_widget.n` of Tk. The plan maps them to the pseudo-classes.

## The table of named colors

The 148 named colors of CSS Color Module Level 4 are data from that specification. `src/css/colors.zig` has the names and values, sorted by name. The data was read from a published copy of the table (the `CSS4_COLORS` table of a plotting library on the development machine) and checked for the count of 148 and for three values (`rebeccapurple`, `gray`, `green`). The file has no code of that library.
