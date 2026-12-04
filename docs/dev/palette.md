# A palette of our own for ztk and the Tk modern theme

Status: proposal. This page defines the colors of the modern look of ztk (`src/themes/modern.css`) and of the Tk Wayland theme (`library/ttk/modernTheme.tcl`, `wayland/ttkWaylandTheme.c`, branch `wl-render-theme`). One definition gives both. A script (`gen.py`) makes every value from the definition and checks it. `emit.py` writes this page, `palette.css`, `palette.tcl`, and `palette.html`.

## 1. Sources read

- ztk `origin/main:src/themes/modern.css`, light and dark `:root` blocks: `--bg --fg --muted --accent --warning --danger --accent-fg --border --field-bg --focus-ring --accent-hover --knob --tip-bg --tip-fg --shadow --ring-soft --thumb --thumb-hover --track --chrome --chrome-hover --close-fg`. Dark has no `--close-fg`. One literal: `rgba(0, 0, 0, 0.32)` for `Frame.dialog-scrim` (line 299).
- Tk `origin/wl-render-theme:library/ttk/modernTheme.tcl`, `array set palette`: `bg fg muted accent accentfg accenthover border field ring knob thumb thumbhover track hover`, for `light` and `dark`.
- Tk `wayland/ttkWaylandTheme.c`: element defaults `#ffffff`, `#c7c7cc`, `#2563eb`, `#999999`, `#6e6e73`.

## 2. The definition

All values are OKLCH. The script makes the sRGB hex values. An out-of-gamut color keeps its L and hue; the script cuts its chroma by bisection.

| Part | Hue | Chroma | Why |
|---|---|---|---|
| Neutral ramp | 85 (warm stone) | `0.0045 + 0.005 * 4L(1-L)`: 0.0045 at the ends, 0.0095 at L 0.5 | A warm tint. The common UI grays are cool (hue 250 to 290). It is 137 degrees from the accent, so the accent stays clear against it. |
| Accent | 222 (steel blue-green) | 0.075 (muted) | It reads as an action color. It is 33 degrees from the band 255-265 of the common UI blues, and 72 degrees from the success green. |
| Success | 150 | 0.10 | Green, far from the accent. |
| Warning | 70 | 0.10 | Ochre. |
| Danger | 27 | 0.10 | Brick red. |

Lightness steps. The neutral surfaces have fixed L values. The script finds each text, border, and control color: it moves L from the surface in steps of 0.0025 until every contrast rule passes. So each value is the calmest one that passes.

| Step | Light L | Dark L | HC light L | HC dark L |
|---|---|---|---|---|
| `raised` | 0.997 | 0.265 | 0.998 | 0.160 |
| `surface` | 0.991 | 0.240 | 0.998 | 0.149 |
| `bg` | 0.962 | 0.210 | 0.991 | 0.140 |
| `hover` | 0.931 | 0.301 | 0.950 | 0.261 |
| `menu-hover` | 0.931 | 0.321 | 0.950 | 0.261 |
| `track` | 0.941 | 0.257 | 0.991 | 0.140 |
| `chrome` | 0.931 | 0.183 | 0.991 | 0.140 |
| `pressed` | 0.904 | 0.329 | 0.931 | 0.301 |
| `border` | 0.830 | 0.376 | 0.560 | 0.580 |
| `border-strong` | 0.618 | 0.570 | 0.532 | 0.671 |
| `thumb` | 0.624 | 0.536 | 0.560 | 0.671 |
| `disabled-fg` | 0.661 | 0.469 | 0.532 | 0.634 |
| `muted` | 0.518 | 0.793 | 0.429 | 0.858 |
| `fg` | 0.236 | 0.941 | 0.129 | 0.986 |

Rules for the solved steps (light and dark; HC values in section 8):

- `fg`: fixed L (0.235 light, 0.940 dark). It must give 7:1 and APCA Lc 75 on each text surface.
- `muted`: the first L with 4.5:1 on `bg surface raised hover chrome menu-hover`, and Lc 60 on each of them.
- `border`: the first L with 1.5:1 on `bg surface raised`. Only for separators and decoration.
- `border-strong`: the first L with 3:1 on `bg surface raised hover track` (light and HC also Lc 45 on `bg`). For each boundary that identifies a control.
- `thumb`: the first L with 3:1 on `track bg surface`. `thumb-hover` is 0.10 further.
- `success warning danger`: the first L with 4.5:1 for their text (white-ish in light, ink in dark), Lc 60 for that text, and 3:1 on `bg` and `surface`.
- Accent tokens: the system accent rule (section 6) on our seed `oklch(0.55 0.075 222)`. So the default and a user accent pass the same checks.
- Alpha tokens: `shadow` and `scrim` are `oklch(0.15 ...)` of the neutral hue at alpha 0.20/0.32 (light) and 0.45/0.55 (dark). `accent-soft` is the accent at 0.18 (light) and 0.28 (dark).

## 3. Tokens, light and dark

The contrast column gives WCAG 2.x ratio / APCA Lc (absolute) for the pair in the last column.


| Token | light | light: WCAG / APCA | dark | dark: WCAG / APCA | Pair |
|---|---|---|---|---|---|
| `bg` | `#f4f2ef` (L 0.962) | 14.89 / Lc 98 | `#1a1814` (L 0.210) | 14.89 / Lc 93 | fg on it |
| `surface` | `#fdfcf8` (L 0.991) | 16.21 / Lc 104 | `#211f1b` (L 0.240) | 13.82 / Lc 92 | fg on it |
| `raised` | `#fffefb` (L 0.997) | 16.50 / Lc 105 | `#272521` (L 0.265) | 12.85 / Lc 90 | fg on it |
| `chrome` | `#eae8e4` (L 0.931) | 13.60 / Lc 91 | `#14120f` (L 0.183) | 15.70 / Lc 93 | fg on it |
| `hover` | `#eae8e4` (L 0.931) | 13.60 / Lc 91 | `#302e29` (L 0.301) | 11.39 / Lc 88 | fg on it |
| `pressed` | `#e1dfdb` (L 0.904) | 12.50 / Lc 85 | `#373530` (L 0.329) | 10.29 / Lc 86 | fg on it |
| `track` | `#edebe7` (L 0.941) | 3.01 / Lc 56 | `#25231e` (L 0.257) | 3.04 / Lc 25 | thumb on it |
| `fg` | `#201e1a` (L 0.236) | 14.89 / Lc 96 | `#edebe7` (L 0.941) | 14.89 / Lc 94 | on bg |
| `muted` | `#6b6862` (L 0.518) | 4.97 / Lc 70 | `#bebbb6` (L 0.793) | 9.26 / Lc 65 | on bg |
| `border` | `#c9c7c2` (L 0.830) | 1.51 / Lc 22 | `#43413c` (L 0.376) | 1.74 / Lc 8 | vs bg |
| `border-strong` | `#88857f` (L 0.618) | 3.29 / Lc 57 | `#7a7771` (L 0.570) | 3.97 / Lc 30 | vs bg |
| `accent` | `#397b91` (L 0.549) | 4.26 / Lc 65 | `#2f7287` (L 0.518) | 3.27 / Lc 24 | vs bg |
| `accent-hover` | `#2e7187` (L 0.515) | 5.40 / Lc 76 | `#35788d` (L 0.538) | 4.90 / Lc 73 | accent-fg on it |
| `accent-pressed` | `#22677c` (L 0.480) | 6.27 / Lc 80 | `#3c7d94` (L 0.557) | 4.54 / Lc 71 | accent-fg on it |
| `accent-fg` | `#fffdfa` (L 0.995) | 4.68 / Lc 77 | `#fffdfa` (L 0.995) | 5.33 / Lc 81 | on accent |
| `accent-soft` | `rgba(57, 123, 145, 0.18)` |  | `rgba(47, 114, 135, 0.28)` |  | alpha over bg |
| `focus-ring` | `#5394ab` (L 0.632) | 1.40 / Lc 11 | `#90d3eb` (L 0.830) | 3.28 / Lc 48 | vs accent |
| `selection-bg` | `#b4e0f0` (L 0.881) | 11.78 / Lc 82 | `#153e4b` (L 0.341) | 9.68 / Lc 85 | selection-fg on it |
| `selection-fg` | `#201e1a` (L 0.236) | 11.78 / Lc 81 | `#edebe7` (L 0.941) | 9.68 / Lc 87 | on selection-bg |
| `disabled-fg` | `#95928c` (L 0.661) | 2.78 / Lc 50 | `#5d5a55` (L 0.469) | 2.58 / Lc 17 | on bg (exempt) |
| `disabled-bg` | `#eeede9` (L 0.946) | 2.65 / Lc 52 | `#23211d` (L 0.248) | 2.34 / Lc 17 | disabled-fg on it |
| `menu-bg` | `#fffefb` (L 0.997) | 16.50 / Lc 105 | `#272521` (L 0.265) | 12.85 / Lc 90 | fg on it |
| `menu-hover` | `#eae8e4` (L 0.931) | 13.60 / Lc 91 | `#35332e` (L 0.321) | 10.60 / Lc 87 | fg on it |
| `tooltip-bg` | `#302e29` (L 0.301) | 12.65 / Lc 95 | `#e0ded9` (L 0.901) | 12.38 / Lc 85 | tooltip-fg on it |
| `tooltip-fg` | `#f8f7f3` (L 0.976) | 12.65 / Lc 98 | `#201e1a` (L 0.236) | 12.38 / Lc 84 | on tooltip-bg |
| `thumb` | `#8a8781` (L 0.624) | 3.01 / Lc 52 | `#706d67` (L 0.536) | 3.04 / Lc 24 | vs track |
| `thumb-hover` | `#6d6a64` (L 0.525) | 4.53 / Lc 65 | `#8d8a84` (L 0.634) | 4.56 / Lc 37 | vs track |
| `knob` | `#fffefc` (L 0.997) | 4.72 / Lc 78 | `#f0eeea` (L 0.950) | 4.67 / Lc 71 | vs accent |
| `success` | `#428252` (L 0.551) | 4.13 / Lc 64 | `#7cbe8a` (L 0.743) | 8.09 / Lc 58 | vs bg |
| `success-fg` | `#fffdfa` (L 0.995) | 4.55 / Lc 76 | `#13110e` (L 0.179) | 8.61 / Lc 60 | on success |
| `warning` | `#9c6b2c` (L 0.567) | 4.13 / Lc 64 | `#daa668` (L 0.760) | 8.13 / Lc 58 | vs bg |
| `warning-fg` | `#fffdfa` (L 0.995) | 4.54 / Lc 76 | `#13110e` (L 0.179) | 8.65 / Lc 60 | on warning |
| `danger` | `#ac6058` (L 0.574) | 4.11 / Lc 64 | `#ec9a90` (L 0.766) | 8.10 / Lc 58 | vs bg |
| `danger-fg` | `#fffdfa` (L 0.995) | 4.53 / Lc 76 | `#13110e` (L 0.179) | 8.61 / Lc 60 | on danger |
| `shadow` | `rgba(12, 11, 8, 0.20)` |  | `rgba(12, 11, 8, 0.45)` |  | alpha over bg |
| `scrim` | `rgba(12, 11, 8, 0.32)` |  | `rgba(12, 11, 8, 0.55)` |  | alpha over bg |

## 4. Accessibility rules: summary

| WCAG 2.2 criterion | What we check | Result |
|---|---|---|
| 1.4.3 Contrast (AA) | `muted`, `accent-fg`, `selection-fg`, status text: 4.5:1 | pass, all sets |
| 1.4.6 Contrast (AAA) | `fg` 7:1 on every text surface, `tooltip-fg` 7:1; HC: all text 7:1 | pass, all sets |
| 1.4.11 Non-text contrast | `border-strong` (entry, spinbox, check box, radio, segmented, slider track, switch track), `accent` (selected tab marker, segmented selection, checked box), `thumb`, `knob`, status fills: 3:1 against each adjacent color; HC 4.5:1 | pass, all sets |
| 2.4.7 Focus visible | each focusable widget draws `focus-ring` | pass (ring rules below) |
| 2.4.11 Focus not obscured | the ring is outside the widget and over `bg`; no token makes it the same as `bg` | pass |
| 2.4.13 Focus appearance (AAA) | ring 2 px (HC 3 px). Light and HC: a 2 px gap of `bg` (`outline-offset`) between ring and control, so the ring is checked against `bg surface raised` only (light 3:1, HC 7:1; HC also 1.5:1 against the accent). Dark: no gap, so 3:1 against `bg surface raised accent accent-hover` | pass, all sets |
| Disabled text | exempt from 1.4.3. Light 2.8:1, dark 2.6:1 on `bg`; HC 4.5:1 or more | noted |

| APCA (second view) | body Lc 75, muted Lc 60, UI Lc 45 | see below |


| Set | WCAG checks | WCAG fail | APCA checks | APCA below target |
|---|---|---|---|---|
| light | 50 | 0 | 44 | 0 |
| dark | 51 | 0 | 46 | 15 |
| hc-light | 50 | 0 | 44 | 0 |
| hc-dark | 50 | 0 | 44 | 4 |

APCA values below the target (WCAG passes for each of them):


- light: none.
- dark: border-strong vs bg (Lc 30), border-strong vs surface (Lc 29), border-strong vs raised (Lc 28), border-strong vs hover (Lc 26), border-strong vs track (Lc 28), accent vs bg (Lc 24), accent vs surface (Lc 23), accent-hover vs bg (Lc 26), accent-pressed vs bg (Lc 29), thumb vs track (Lc 24), thumb-hover vs track (Lc 37), thumb vs bg (Lc 25), thumb-hover vs bg (Lc 39), thumb vs surface (Lc 24), thumb-hover vs surface (Lc 38).
- hc-light: none.
- hc-dark: accent-fg on accent-hover (Lc 55), accent-fg on accent-pressed (Lc 51), border-strong vs raised (Lc 45), border-strong vs hover (Lc 42).

Accepted (owner decision): the dark UI parts stay below Lc 45. WCAG 2.2 is the rule; APCA is a second view. Why dark is below the target: APCA asks much more of light parts on a dark ground than WCAG does. Lc 45 for `border-strong` needs L 0.67 in dark, which makes each entry outline bright. The accent cannot reach Lc 45 in dark: a ring that touches the accent with 3:1, and a white label with 4.5:1 on the accent and on its lighter hover and pressed fills, keep the accent at a relative luminance of about 0.12 to 0.18 (ours: 0.144).

Hover and pressed states are in the full table (section 12): `fg` on `hover` and `pressed`, `accent-fg` on `accent-hover` and `accent-pressed`, the ring on `accent-hover`, and `accent-hover`/`accent-pressed` against `bg`.

## 5. State cues that are not color

| State | Cue other than color | Where |
|---|---|---|
| Focus | a ring of 2 px (HC 3 px) around the widget, 2 px out (light, HC) | all focusable widgets |
| Checked check box | a check mark; indeterminate: a dash | `Checkbutton::indicator` |
| Selected radio | a dot in the circle | `Radiobutton::indicator` |
| Switch on | the knob moves to the other end | `Checkbutton.switch` |
| Selected tab | the indicator line under the tab; the label goes from `muted` to `fg`. HC: the selected label is bold | `TNotebook::indicator` |
| Segmented selection | a filled segment; HC: a check mark (U+2713) before the selected label, and a 2 px `border-strong` outline | `Radiobutton.segmented:checked` |
| Selected text or row | a filled band behind the text | entries, listbox, treeview |
| Menu item under the pointer | a filled band; keyboard focus moves with it | menus |
| Disabled | no hover and no press response; HC: a dashed border on fields and buttons | all widgets |
| Error and warning | the dialog icon has a shape (`!` and `x`), not only a color | `Label.dialog-icon` |
| Pressed button | the fill changes and the label moves 0 px; HC: the border goes to 2 px | `Button` |

The HC cues are part of this spec: the bold selected tab label, the check mark on the selected segment, the dashed disabled border, and the 2 px pressed border. The current `modern.css` and the Tk theme do not have them yet.

## 6. System accent rule

The palette is the default. Where the desktop gives settings, the theme follows them:

| Setting | Linux (portal `org.freedesktop.appearance`) | macOS | Windows |
|---|---|---|---|
| Light or dark | `color-scheme` | `NSApp.effectiveAppearance` | `UISettings` foreground color / `AppsUseLightTheme` |
| Accent | `accent-color` (RGB doubles) | `NSColor.controlAccentColor` | `UISettings.GetColorValue(Accent)` |
| More contrast | `contrast` = 1 | `accessibilityDisplayShouldIncreaseContrast` | High Contrast on (`SPI_GETHIGHCONTRAST`) |
| Reduced motion | `reduced-motion` = 1 | `accessibilityDisplayShouldReduceMotion` | `UISettings.AnimationsEnabled` = false |

From a user RGB accent, the rule makes `accent accent-hover accent-pressed accent-fg focus-ring selection-bg selection-fg` for each scheme. It keeps the user hue and chroma. It moves only lightness. (When a color at the new L is out of the sRGB gamut, the chroma goes down to the gamut edge at that L.)

```
derive(user_rgb, base, scheme, hc):
    (Lu, Cu, h) = oklch(user_rgb)
    (dH, dP)    = light, hc-light: (-0.035, -0.070)   # darker
                  dark:            (+0.020, +0.040)   # lighter: hover +dL, pressed +2dL
                  hc-dark:         (-0.030, -0.055)
    gap         = scheme != dark     # 2 px of bg between ring and control
    fgmin       = hc ? 7.0 : 4.5
    GRID        = 0.20, 0.2025, ..., 0.98
    for L in GRID, nearest to Lu first (ties: lower L first):
        a, ah, ap = oklch(L, Cu, h), oklch(L+dH, Cu, h), oklch(L+dP, Cu, h)
        if contrast(a, bg) < 3 or contrast(a, surface) < 3
           or contrast(ah, bg) < 3 or contrast(ap, bg) < 3: next L
        for fg in (base.white, base.ink):
            if min(contrast(fg, a), contrast(fg, ah), contrast(fg, ap)) < fgmin: next fg
            ring = oklch(R, Cu, h), R in GRID:
                     light (gap): the highest R with contrast(ring, x) >= 3 for x in bg, surface, raised
                     dark (no gap): the first R above L, then below, outward,
                                    with contrast(ring, x) >= 3 for x in bg, surface, raised, a, ah
                     hc (gap):      the first R from L outward (light: darker first, dark: lighter first)
                                    with contrast(ring, x) >= 7 for x in bg, surface, raised
                                    and contrast(ring, a) >= 1.5
            if no ring: next fg
            if hc: selection = (a, fg)
            else:  Ls = dark ? 0.34 : 0.88; step = dark ? +0.0025 : -0.0025
                   selection-bg = first oklch(Ls, min(Cu, 0.05), h) with contrast(base.fg, it) >= 7
                   selection-fg = base.fg
            return a, ah, ap, fg, ring, selection
    fail
```

Notes:

- The accent label is `white` (neutral L 0.995) when it passes, else `ink` (neutral L 0.18).
- Hover and pressed are darker than the accent in light and HC, and lighter in dark (+0.02 and +0.04 in L). The rule checks the white label on all three fills.
- In light the ring does not touch the accent, so it is the lightest ring with 3:1 against the surfaces.
- The selection tint caps chroma at 0.05. A tint carries text, so it stays calm.

Check: `python3 -I gen.py DIR` runs the rule on 500 random sRGB accents (seed 20261204) and on the 9 named test accents below, for all 4 sets. It exits with code 1 on any failure. Result: failures light 0, dark 0, hc-light 0, hc-dark 0.

The 9 named test accents are our own inputs: OKLCH L 0.60, C 0.12 (slate: C 0.03), one hue each. They are not the values of any desktop.


| Input | OKLCH in | Set | accent | hover | pressed | accent-fg | ring | selection | fg/accent | ring/accent | ring/bg |
|---|---|---|---|---|---|---|---|---|---|---|---|
| red `#bd615b` | 0.60 0.119 25 | light | `#b65a55` | `#aa504b` | `#9e4641` | `#fffdfa` | `#cf716a` | `#f7ccc7` | 4.51 | 1.36 | 3.02 |
| red `#bd615b` | 0.60 0.119 25 | dark | `#bd615b` | `#c46761` | `#cb6d67` | `#13110e` | `#ffdcd8` | `#4f2d2b` | 4.51 | 3.28 | 13.91 |
| red `#bd615b` | 0.60 0.119 25 | hc-light | `#933b38` | `#88312e` | `#7c2625` | `#fffdfa` | `#731e1e` | `#933b38` | 7.08 | 1.51 | 10.58 |
| red `#bd615b` | 0.60 0.119 25 | hc-dark | `#f6948d` | `#ec8b83` | `#e3837c` | `#13110e` | `#ffc9c4` | `#f6948d` | 8.56 | 1.51 | 13.66 |
| orange `#b66b31` | 0.60 0.120 55 | light | `#ad6327` | `#a1581b` | `#964e0a` | `#fffdfa` | `#c67a41` | `#f2d0b9` | 4.51 | 1.36 | 3.00 |
| orange `#b66b31` | 0.60 0.120 55 | dark | `#b66b31` | `#bc7137` | `#c3773e` | `#13110e` | `#ffe0cc` | `#4c311e` | 4.61 | 3.27 | 14.17 |
| orange `#b66b31` | 0.60 0.120 55 | hc-light | `#894500` | `#7b3d00` | `#6e3600` | `#fffdfa` | `#622f00` | `#894500` | 7.10 | 1.51 | 10.62 |
| orange `#b66b31` | 0.60 0.120 55 | hc-dark | `#ec9d64` | `#e2935b` | `#da8c53` | `#13110e` | `#ffcba9` | `#ec9d64` | 8.59 | 1.50 | 13.62 |
| yellow `#977e0d` | 0.60 0.120 95 | light | `#8b7300` | `#7f6900` | `#745f00` | `#fffdfa` | `#a48a23` | `#e2d8b3` | 4.55 | 1.37 | 3.01 |
| yellow `#977e0d` | 0.60 0.120 95 | dark | `#977e0e` | `#9d841a` | `#a48a23` | `#13110e` | `#ffe99a` | `#403817` | 4.76 | 3.27 | 14.67 |
| yellow `#977e0d` | 0.60 0.120 95 | hc-light | `#695600` | `#5e4d00` | `#534400` | `#fffdfa` | `#4a3c00` | `#695600` | 7.05 | 1.51 | 10.56 |
| yellow `#977e0d` | 0.60 0.120 95 | hc-dark | `#c7ad4d` | `#bda442` | `#b69c3a` | `#13110e` | `#eed474` | `#c7ad4d` | 8.54 | 1.50 | 13.56 |
| green `#4d9351` | 0.60 0.121 145 | light | `#3e8443` | `#337a39` | `#286f2f` | `#fffdfa` | `#559b59` | `#c4e1c4` | 4.51 | 1.36 | 3.02 |
| green `#4d9351` | 0.60 0.121 145 | dark | `#4d9351` | `#539957` | `#599f5d` | `#13110e` | `#beffbf` | `#273f28` | 5.03 | 3.25 | 15.40 |
| green `#4d9351` | 0.60 0.121 145 | hc-light | `#1c6525` | `#0e5b1a` | `#005111` | `#fffdfa` | `#00480e` | `#1c6525` | 7.04 | 1.52 | 10.58 |
| green `#4d9351` | 0.60 0.121 145 | hc-dark | `#79c07b` | `#6fb672` | `#68ae6b` | `#13110e` | `#9fe8a1` | `#79c07b` | 8.65 | 1.51 | 13.78 |
| teal `#00948e` | 0.60 0.104 190 | light | `#00837e` | `#007773` | `#006c68` | `#fffdfa` | `#199c96` | `#b3e3de` | 4.55 | 1.37 | 3.01 |
| teal `#00948e` | 0.60 0.104 190 | dark | `#01948e` | `#159b94` | `#22a19b` | `#13110e` | `#b0fff9` | `#11403d` | 5.05 | 3.29 | 15.63 |
| teal `#00948e` | 0.60 0.104 190 | hc-light | `#00635f` | `#005854` | `#004d4a` | `#fffdfa` | `#004643` | `#00635f` | 7.01 | 1.51 | 10.45 |
| teal `#00948e` | 0.60 0.104 190 | hc-dark | `#4dc1ba` | `#41b7b0` | `#37afa8` | `#13110e` | `#78e9e1` | `#4dc1ba` | 8.66 | 1.51 | 13.79 |
| blue `#4284c5` | 0.60 0.120 250 | light | `#3679b9` | `#2b6ead` | `#1f64a2` | `#fffdfa` | `#4e90d2` | `#bfdbf8` | 4.50 | 1.36 | 3.01 |
| blue `#4284c5` | 0.60 0.120 250 | dark | `#4284c5` | `#488acc` | `#4e90d2` | `#13110e` | `#daecff` | `#233a51` | 4.79 | 3.26 | 14.71 |
| blue `#4284c5` | 0.60 0.120 250 | hc-light | `#135a98` | `#01508d` | `#00467d` | `#fffdfa` | `#003f71` | `#135a98` | 7.03 | 1.51 | 10.49 |
| blue `#4284c5` | 0.60 0.120 250 | hc-dark | `#72b5f9` | `#69abef` | `#61a3e6` | `#13110e` | `#b8dbff` | `#72b5f9` | 8.70 | 1.51 | 13.86 |
| purple `#916cb9` | 0.60 0.120 305 | light | `#8a65b1` | `#7f5ba6` | `#75509b` | `#fffdfa` | `#a17cca` | `#dfd0f3` | 4.52 | 1.37 | 3.01 |
| purple `#916cb9` | 0.60 0.120 305 | dark | `#916cb9` | `#9772c0` | `#9d78c6` | `#13110e` | `#ecdeff` | `#3e314d` | 4.53 | 3.26 | 13.89 |
| purple `#916cb9` | 0.60 0.120 305 | hc-light | `#6c4791` | `#623d86` | `#58337b` | `#fffdfa` | `#512c73` | `#6c4791` | 7.02 | 1.51 | 10.45 |
| purple `#916cb9` | 0.60 0.120 305 | hc-dark | `#c59ff0` | `#bb95e6` | `#b38edd` | `#13110e` | `#e3cdff` | `#c59ff0` | 8.61 | 1.51 | 13.69 |
| pink `#b4608a` | 0.60 0.119 350 | light | `#ae5a84` | `#a2507a` | `#974670` | `#fffdfa` | `#c6719b` | `#f2cbdc` | 4.50 | 1.36 | 3.01 |
| pink `#b4608a` | 0.60 0.119 350 | dark | `#b5618b` | `#bc6791` | `#c26d97` | `#13110e` | `#ffdbea` | `#4c2d3c` | 4.53 | 3.28 | 13.99 |
| pink `#b4608a` | 0.60 0.119 350 | hc-light | `#8c3c66` | `#81325c` | `#762853` | `#fffdfa` | `#6d1f4a` | `#8c3c66` | 7.00 | 1.52 | 10.52 |
| pink `#b4608a` | 0.60 0.119 350 | hc-dark | `#ed94bf` | `#e38bb5` | `#db83ae` | `#13110e` | `#ffc6e0` | `#ed94bf` | 8.61 | 1.50 | 13.66 |
| slate `#738292` | 0.60 0.030 250 | light | `#687787` | `#5e6d7c` | `#546372` | `#fffdfa` | `#7e8d9d` | `#c9daeb` | 4.52 | 1.35 | 3.04 |
| slate `#738292` | 0.60 0.030 250 | dark | `#738292` | `#798898` | `#7f8e9e` | `#13110e` | `#dbecfe` | `#2c3947` | 4.79 | 3.27 | 14.72 |
| slate `#738292` | 0.60 0.030 250 | hc-light | `#4b5968` | `#414f5e` | `#384654` | `#fffdfa` | `#313f4d` | `#4b5968` | 7.06 | 1.50 | 10.50 |
| slate `#738292` | 0.60 0.030 250 | hc-dark | `#a1b1c2` | `#98a7b8` | `#90a0b0` | `#13110e` | `#c7d8ea` | `#a1b1c2` | 8.60 | 1.51 | 13.69 |

`palette.tcl` has the same rule as the proc `::ttk::theme::modern::accentPalette rgb scheme`. A cross-check runs it in tclsh on the 9 named accents and 40 random accents and compares each value with the Python result.

## 7. Mapping from the current values

### ztk `modern.css`

| Current token | Current light | Current dark | New token | New light | New dark | Note |
|---|---|---|---|---|---|---|
| `--bg` | `#f5f5f7` | `#1e1e1e` | `bg` | `#f4f2ef` | `#1a1814` |  |
| `--fg` | `#1d1d1f` | `#f2f2f2` | `fg` | `#201e1a` | `#edebe7` |  |
| `--muted` | `#6e6e73` | `#a0a0a5` | `muted` | `#6b6862` | `#bebbb6` |  |
| `--accent` | `#2563eb` | `#4c8dff` | `accent` | `#397b91` | `#2f7287` |  |
| `--accent-hover` | `#1d4ed8` | `#6aa0ff` | `accent-hover` | `#2e7187` | `#35788d` | dark hover stays lighter than the accent |
| `--accent-fg` | `#ffffff` | `#0b1220` | `accent-fg` | `#fffdfa` | `#fffdfa` |  |
| `--warning` | `#f59e0b` | `#fbbf24` | `warning` | `#9c6b2c` | `#daa668` |  |
| `--danger` | `#ef4444` | `#f87171` | `danger` | `#ac6058` | `#ec9a90` |  |
| `--border` | `#c7c7cc` | `#48484a` | `border / border-strong` | `#c9c7c2` | `#43413c` | separators keep `border`; Entry, Spinbox, Checkbutton and Radiobutton indicators, `Radiobutton.segmented`, Scale trough, TButton outline use `border-strong` (1.4.11) |
| `--field-bg` | `#ffffff` | `#2a2a2c` | `surface` | `#fdfcf8` | `#211f1b` | name kept as an alias |
| `--focus-ring` | `#7aa2f7` | `#7aa2f7` | `focus-ring` | `#5394ab` | `#90d3eb` | one value for each scheme; draw it at `outline-offset: var(--focus-offset)` |
| `--knob` | `#ffffff` | `#f2f2f2` | `knob` | `#fffefc` | `#f0eeea` |  |
| `--tip-bg` | `#1d1d1f` | `#f2f2f2` | `tooltip-bg` | `#302e29` | `#e0ded9` | also the toast |
| `--tip-fg` | `#f5f5f7` | `#1d1d1f` | `tooltip-fg` | `#f8f7f3` | `#201e1a` |  |
| `--shadow` | `rgba(0,0,0,.22)` | `rgba(0,0,0,.5)` | `shadow` | `rgba(12, 11, 8, 0.20)` | `rgba(12, 11, 8, 0.45)` | tinted with the neutral hue |
| `--ring-soft` | `rgba(37,99,235,.2)` | `rgba(76,141,255,.25)` | `accent-soft` | `rgba(57, 123, 145, 0.18)` | `rgba(47, 114, 135, 0.28)` | banner, slider halo |
| `--thumb` | `rgba(0,0,0,.38)` | `rgba(255,255,255,.4)` | `thumb` | `#8a8781` | `#706d67` | solid now, 3:1 vs track |
| `--thumb-hover` | `rgba(0,0,0,.55)` | `rgba(255,255,255,.6)` | `thumb-hover` | `#6d6a64` | `#8d8a84` |  |
| `--track` | `rgba(0,0,0,.05)` | `rgba(255,255,255,.07)` | `track` | `#edebe7` | `#25231e` | solid now |
| `--chrome` | `#e8e8ea` | `#2c2c2e` | `chrome` | `#eae8e4` | `#14120f` | title bar |
| `--chrome-hover` | `rgba(0,0,0,.1)` | `rgba(255,255,255,.14)` | `hover` | `#eae8e4` | `#302e29` |  |
| `--close-fg` | `#ffffff` | `(light value)` | `danger-fg` | `#fffdfa` | `#13110e` |  |
| `rgba(0, 0, 0, 0.32)` (line 299) | `literal` | `literal` | `scrim` | `rgba(12, 11, 8, 0.32)` | `rgba(12, 11, 8, 0.55)` | new token `--scrim` |
| `Radiobutton.segmented:hover` uses `--bg` |  |  | `hover` | `#eae8e4` | `#302e29` |  |

New ztk tokens: `--surface --raised --hover --pressed --border-strong --accent-pressed --accent-soft --selection-bg --selection-fg --disabled-fg --disabled-bg --menu-bg --menu-hover --success --success-fg --warning-fg --danger-fg --scrim --focus-width`. `palette.css` keeps every current name, so the current rules work with no change. The changes to rules that 1.4.11 needs: use `--border-strong` for `Entry`, `Spinbox`, the check box and radio indicators, `Radiobutton.segmented`, and the scale trough.

### Tk `modernTheme.tcl`

| Key | Old light | Old dark | New token | New light | New dark |
|---|---|---|---|---|---|
| `bg` | `#f5f5f7` | `#1e1e1e` | bg | `#f4f2ef` | `#1a1814` |
| `fg` | `#1d1d1f` | `#f2f2f2` | fg | `#201e1a` | `#edebe7` |
| `muted` | `#6e6e73` | `#a0a0a5` | muted | `#6b6862` | `#bebbb6` |
| `accent` | `#2563eb` | `#4c8dff` | accent | `#397b91` | `#2f7287` |
| `accentfg` | `#ffffff` | `#0b1220` | accent-fg | `#fffdfa` | `#fffdfa` |
| `accenthover` | `#1d4ed8` | `#6aa0ff` | accent-hover | `#2e7187` | `#35788d` |
| `border` | `#c7c7cc` | `#48484a` | border, and border-strong for -bordercolor of fields and -troughcolor of the scale | `#c9c7c2` | `#43413c` |
| `field` | `#ffffff` | `#2a2a2c` | surface | `#fdfcf8` | `#211f1b` |
| `ring` | `#7aa2f7` | `#7aa2f7` | focus-ring | `#5394ab` | `#90d3eb` |
| `knob` | `#ffffff` | `#f2f2f2` | knob | `#fffefc` | `#f0eeea` |
| `thumb` | `#98989a` | `#787878` | thumb | `#8a8781` | `#706d67` |
| `thumbhover` | `#6e6e6f` | `#a5a5a5` | thumb-hover | `#6d6a64` | `#8d8a84` |
| `track` | `#e9e9eb` | `#2e2e2e` | track | `#edebe7` | `#25231e` |
| `hover` | `#ebebed` | `#333335` | hover | `#eae8e4` | `#302e29` |

### Tk `ttkWaylandTheme.c` element defaults

These are the values before the theme sets its options. Use the light values of the new tokens.

| Default | New token | New value |
|---|---|---|
| RoundBorder -background `#ffffff` (lines 115, 140) | `surface` | `#fdfcf8` |
| RoundBorder -bordercolor `#c7c7cc` (lines 117, 142) | `border-strong` | `#88857f` |
| Indicator -background `#ffffff` (283) | `surface` | `#fdfcf8` |
| Indicator -bordercolor `#c7c7cc` (285) | `border-strong` | `#88857f` |
| Indicator -selectcolor `#2563eb` (287) | `accent` | `#397b91` |
| Indicator -markcolor `#ffffff` (289) | `accent-fg` | `#fffdfa` |
| Pill -background `#999999` (418, switch off) | `border-strong` | `#88857f` |
| Pill -background `#ffffff` (462) | `knob` | `#fffefc` |
| Pill -bordercolor `#c7c7cc` (464) | `border-strong` | `#88857f` |
| Chevron -color `#6e6e73` (654) | `muted` | `#6b6862` |

## 8. High contrast set

The theme uses this set when the desktop asks for more contrast. Rules:

- All text 7:1 on every surface, `muted` too. `fg` is neutral L 0.13 (light) and 0.985 (dark).
- `border` and `border-strong` 4.5:1 on each surface. No surface is only a little different from its neighbor: `bg`, `surface`, `raised`, `track`, and `chrome` are near equal, and borders separate them.
- Accent label 7:1. In HC dark the accent is light and the label is ink.
- Focus ring 3 px, `outline-offset` 2 px. The ring is 7:1 against `bg surface raised` and 1.5:1 against the accent; the gap of `bg` separates it from the control.
- Selection uses `accent` and `accent-fg`. Menu hover is a neutral band with 7:1 for `fg` and `muted` on it.
- Disabled text 4.5:1, with the dashed border cue of section 5.
- Selected and checked states use the cues of section 5:
  - the selected tab label is bold, over a 3 px indicator line;
  - the selected segment has a check mark before its label and a 2 px outline;
  - a checked box has its check mark, a selected radio its dot, a switch its knob position.


| Token | hc-light | hc-light: WCAG / APCA | hc-dark | hc-dark: WCAG / APCA | Pair |
|---|---|---|---|---|---|
| `bg` | `#fdfcf8` (L 0.991) | 19.61 / Lc 106 | `#0a0906` (L 0.140) | 19.10 / Lc 103 | fg on it |
| `surface` | `#fffefd` (L 0.998) | 19.99 / Lc 107 | `#0c0b08` (L 0.149) | 18.88 / Lc 103 | fg on it |
| `raised` | `#fffefd` (L 0.998) | 19.99 / Lc 107 | `#0f0d0a` (L 0.160) | 18.61 / Lc 103 | fg on it |
| `chrome` | `#fdfcf8` (L 0.991) | 19.61 / Lc 106 | `#0a0906` (L 0.140) | 19.10 / Lc 103 | fg on it |
| `hover` | `#f0eeea` (L 0.950) | 17.38 / Lc 97 | `#262420` (L 0.261) | 14.86 / Lc 100 | fg on it |
| `pressed` | `#eae8e4` (L 0.931) | 16.46 / Lc 93 | `#302e29` (L 0.301) | 13.01 / Lc 97 | fg on it |
| `track` | `#fdfcf8` (L 0.991) | 4.54 / Lc 76 | `#0a0906` (L 0.140) | 6.67 / Lc 47 | thumb on it |
| `fg` | `#080705` (L 0.129) | 19.61 / Lc 104 | `#fcfaf6` (L 0.986) | 19.10 / Lc 105 | on bg |
| `muted` | `#524f4a` (L 0.429) | 7.94 / Lc 86 | `#d2d0cb` (L 0.858) | 12.92 / Lc 78 | on bg |
| `border` | `#77746e` (L 0.560) | 4.54 / Lc 71 | `#7d7a74` (L 0.580) | 4.65 / Lc 32 | vs bg |
| `border-strong` | `#6f6c66` (L 0.532) | 5.10 / Lc 74 | `#98958f` (L 0.671) | 6.67 / Lc 45 | vs bg |
| `accent` | `#185f74` (L 0.453) | 6.99 / Lc 83 | `#76b8d0` (L 0.747) | 9.04 / Lc 59 | vs bg |
| `accent-hover` | `#07556a` (L 0.418) | 8.22 / Lc 87 | `#6dafc6` (L 0.718) | 7.72 / Lc 54 | accent-fg on it |
| `accent-pressed` | `#004b5e` (L 0.383) | 9.54 / Lc 91 | `#65a7be` (L 0.693) | 7.02 / Lc 49 | accent-fg on it |
| `accent-fg` | `#fffdfa` (L 0.995) | 7.06 / Lc 88 | `#13110e` (L 0.179) | 8.56 / Lc 60 | on accent |
| `accent-soft` | `rgba(24, 95, 116, 0.18)` |  | `rgba(118, 184, 208, 0.28)` |  | alpha over bg |
| `focus-ring` | `#004355` (L 0.355) | 1.51 / Lc 8 | `#9cdff7` (L 0.867) | 1.50 / Lc 21 | vs accent |
| `selection-bg` | `#185f74` (L 0.453) | 7.06 / Lc 83 | `#76b8d0` (L 0.747) | 8.56 / Lc 58 | selection-fg on it |
| `selection-fg` | `#fffdfa` (L 0.995) | 7.06 / Lc 88 | `#13110e` (L 0.179) | 8.56 / Lc 60 | on selection-bg |
| `disabled-fg` | `#6f6c66` (L 0.532) | 5.10 / Lc 74 | `#8d8a84` (L 0.634) | 5.79 / Lc 40 | on bg (exempt) |
| `disabled-bg` | `#fdfcf8` (L 0.991) | 5.10 / Lc 79 | `#0a0906` (L 0.140) | 5.79 / Lc 42 | disabled-fg on it |
| `menu-bg` | `#fffefd` (L 0.998) | 19.99 / Lc 107 | `#0f0d0a` (L 0.160) | 18.61 / Lc 103 | fg on it |
| `menu-hover` | `#f0eeea` (L 0.950) | 17.38 / Lc 97 | `#262420` (L 0.261) | 14.86 / Lc 100 | fg on it |
| `tooltip-bg` | `#080705` (L 0.129) | 19.61 / Lc 104 | `#fcfaf6` (L 0.986) | 19.32 / Lc 105 | tooltip-fg on it |
| `tooltip-fg` | `#fdfcf8` (L 0.991) | 19.61 / Lc 106 | `#080705` (L 0.129) | 19.32 / Lc 103 | on tooltip-bg |
| `thumb` | `#77746e` (L 0.560) | 4.54 / Lc 71 | `#98958f` (L 0.671) | 6.67 / Lc 45 | vs track |
| `thumb-hover` | `#5a5852` (L 0.460) | 6.93 / Lc 83 | `#b6b4af` (L 0.770) | 9.61 / Lc 62 | vs track |
| `knob` | `#fffefc` (L 0.997) | 7.12 / Lc 89 | `#080705` (L 0.129) | 9.14 / Lc 61 | vs accent |
| `success` | `#236436` (L 0.449) | 6.94 / Lc 83 | `#98daa5` (L 0.830) | 12.24 / Lc 75 | vs bg |
| `success-fg` | `#fffdfa` (L 0.995) | 7.02 / Lc 88 | `#13110e` (L 0.179) | 11.58 / Lc 75 | on success |
| `warning` | `#7c4e02` (L 0.465) | 6.94 / Lc 83 | `#f6c183` (L 0.845) | 12.21 / Lc 75 | vs bg |
| `warning-fg` | `#fffdfa` (L 0.995) | 7.02 / Lc 88 | `#13110e` (L 0.179) | 11.55 / Lc 75 | on warning |
| `danger` | `#8a423b` (L 0.470) | 7.00 / Lc 83 | `#ffbab1` (L 0.850) | 12.24 / Lc 75 | vs bg |
| `danger-fg` | `#fffdfa` (L 0.995) | 7.08 / Lc 88 | `#13110e` (L 0.179) | 11.59 / Lc 75 | on danger |
| `shadow` | `rgba(12, 11, 8, 0.20)` |  | `rgba(12, 11, 8, 0.45)` |  | alpha over bg |
| `scrim` | `rgba(12, 11, 8, 0.32)` |  | `rgba(12, 11, 8, 0.55)` |  | alpha over bg |

## 9. Reduced motion

When the desktop asks for reduced motion:

1. Set every `transition` that moves or scales a part to 0 ms: the switch knob (`Checkbutton.switch::indicator`, now 320 ms spring), the radio dot (`Radiobutton::indicator`, 180 ms), the line under the selected tab (it slides now; it jumps instead), and the slider halo (`Scale::slider` box-shadow).
2. Keep color and opacity transitions of 120 to 160 ms (button, entry clear button, spinbox arrows, check box fill, segmented fill). A short cross-fade does not move anything.
3. Replace `dialog-in` (dialog and scrim) with an opacity cross-fade of 120 ms, or 0 ms. It has no movement now; keep it free of scale or slide.
4. Keep overlay scroll bars visible: no fade-out after 700 ms (`Scrollbar::thumb`). A thumb that appears and goes away is motion that the user did not start.
5. Turn off smooth scroll and kinetic scroll; a wheel step moves the view at once.
6. Stop each indeterminate progress bar animation; show a static striped or pulsing-free bar with a text label.
7. Caret blink: follow the desktop setting; do not add a blink of our own.

## 10. Check that no value comes from another design system

The script compares every hex value of the 4 sets with 519 values of these sources: ztk and Tk today, Apple system colors and Apple web grays, Tailwind v3 (all 22 hues, 50-950), GNOME/libadwaita and Tango, Material (baseline, M3, 500s, grays, Google UI), Fluent, Radix (gray, slate, and step 9 of several hues), Bootstrap 5, and common editor themes.

- Exact matches: none.
- The nearest values (OKLab distance; 0.02 is about the smallest step that a person sees next to it):

| Our value | Nearest source value | Source | Distance |
|---|---|---|---|
| `#edebe7` | `#edebe9` | Fluent | 0.0027 |
| `#e1dfdb` | `#e1dfdd` | Fluent | 0.0027 |
| `#f4f2ef` | `#f3f2f1` | Fluent | 0.0029 |
| `#fffefd` | `#ffffff` | ztk/Tk current | 0.0030 |
| `#f8f7f3` | `#f8f8f2` | editor themes | 0.0033 |
| `#43413c` | `#44403c` | Tailwind v3 | 0.0035 |
| `#f0eeea` | `#eeeeec` | GNOME/libadwaita | 0.0036 |
| `#fffefc` | `#ffffff` | ztk/Tk current | 0.0040 |

These near values are near-white and near-gray steps of the warm neutral ramp. The formula makes them. No value came from a source value.

## 11. Open decisions

Decided by the owner:

1. APCA in dark: the UI parts stay at Lc 22 to 39. Accepted; WCAG 2.2 passes.
2. The light focus ring has a 2 px gap (`--focus-offset: 2px`) and is the lightest ring with 3:1 (`#5394ab`). It no longer has a rule against the accent.
3. In dark, `accent-hover` and `accent-pressed` are lighter than `accent`, in the palette, the accent rule, and the Tcl proc.
4. The HC cues of section 5 are part of the spec.
5. `palette.css` has the `prefers-contrast: more` blocks and a `prefers-reduced-motion: reduce` block.

Still open: ztk must support these two media queries (or a theme class), and the Tk theme must read the desktop settings of section 6.

## 12. Every check


| Rule | Set | Pair | WCAG | Min | WCAG pass | APCA Lc | Lc min | APCA pass | Note |
|---|---|---|---|---|---|---|---|---|---|
| 1.4.6 AAA body | light | fg on bg | 14.89 | 7.0 | pass | 96.0 | 75 | pass |  |
| 1.4.6 AAA body | light | fg on surface | 16.21 | 7.0 | pass | 101.7 | 75 | pass |  |
| 1.4.6 AAA body | light | fg on raised | 16.50 | 7.0 | pass | 103.0 | 75 | pass |  |
| 1.4.6 AAA body | light | fg on hover | 13.60 | 7.0 | pass | 90.1 | 75 | pass |  |
| 1.4.6 AAA body | light | fg on chrome | 13.60 | 7.0 | pass | 90.1 | 75 | pass |  |
| 1.4.6 AAA body | light | fg on menu-hover | 13.60 | 7.0 | pass | 90.1 | 75 | pass |  |
| 1.4.6 AAA body | light | fg on pressed | 12.50 | 7.0 | pass | 84.9 | 75 | pass |  |
| 1.4.3 AA | light | muted on bg | 4.97 | 4.5 | pass | 70.2 | 60 | pass |  |
| 1.4.3 AA | light | muted on surface | 5.41 | 4.5 | pass | 75.9 | 60 | pass |  |
| 1.4.3 AA | light | muted on raised | 5.51 | 4.5 | pass | 77.2 | 60 | pass |  |
| 1.4.3 AA | light | muted on hover | 4.54 | 4.5 | pass | 64.3 | 60 | pass |  |
| 1.4.3 AA | light | muted on chrome | 4.54 | 4.5 | pass | 64.3 | 60 | pass |  |
| 1.4.3 AA | light | muted on menu-hover | 4.54 | 4.5 | pass | 64.3 | 60 | pass |  |
| 1.4.3 AA | light | accent-fg on accent | 4.68 | 4.5 | pass | 77.1 | 60 | pass |  |
| 1.4.3 AA | light | accent-fg on accent-hover | 5.40 | 4.5 | pass | 81.3 | 60 | pass |  |
| 1.4.3 AA | light | accent-fg on accent-pressed | 6.27 | 4.5 | pass | 85.3 | 60 | pass |  |
| 1.4.3 AA | light | selection-fg on selection-bg | 11.78 | 4.5 | pass | 81.3 | 60 | pass |  |
| 1.4.6 AAA | light | tooltip-fg on tooltip-bg | 12.65 | 7.0 | pass | 97.9 | 75 | pass |  |
| 1.4.3 AA | light | success-fg on success | 4.55 | 4.5 | pass | 76.2 | 60 | pass |  |
| 1.4.3 AA | light | warning-fg on warning | 4.54 | 4.5 | pass | 76.1 | 60 | pass |  |
| 1.4.3 AA | light | danger-fg on danger | 4.53 | 4.5 | pass | 75.9 | 60 | pass |  |
| 1.4.11 non-text | light | border-strong (entry, check, radio, slider track) vs bg | 3.29 | 3.0 | pass | 56.8 | 45 | pass |  |
| 1.4.11 non-text | light | border-strong (entry, check, radio, slider track) vs surface | 3.58 | 3.0 | pass | 62.6 | 45 | pass |  |
| 1.4.11 non-text | light | border-strong (entry, check, radio, slider track) vs raised | 3.65 | 3.0 | pass | 63.8 | 45 | pass |  |
| 1.4.11 non-text | light | border-strong (entry, check, radio, slider track) vs hover | 3.01 | 3.0 | pass | 50.9 | 45 | pass |  |
| 1.4.11 non-text | light | border-strong (entry, check, radio, slider track) vs track | 3.09 | 3.0 | pass | 52.6 | 45 | pass |  |
| plain border | light | border (separator) vs bg | 1.51 | 1.5 | pass | 22.4 | - | pass | decorative |
| plain border | light | border (separator) vs surface | 1.65 | 1.5 | pass | 28.2 | - | pass | decorative |
| plain border | light | border (separator) vs raised | 1.67 | 1.5 | pass | 29.5 | - | pass | decorative |
| 1.4.11 non-text | light | accent (tab marker, segmented, checked box) vs bg | 4.26 | 3.0 | pass | 65.2 | 45 | pass |  |
| 1.4.11 non-text | light | accent (tab marker, segmented, checked box) vs surface | 4.63 | 3.0 | pass | 71.0 | 45 | pass |  |
| 1.4.11 non-text | light | accent-hover vs bg | 4.91 | 3.0 | pass | 69.5 | 45 | pass |  |
| 1.4.11 non-text | light | accent-pressed vs bg | 5.70 | 3.0 | pass | 73.8 | 45 | pass |  |
| 1.4.11 non-text | light | thumb vs track | 3.01 | 3.0 | pass | 51.7 | 45 | pass |  |
| 1.4.11 non-text | light | thumb-hover vs track | 4.53 | 3.0 | pass | 65.1 | 45 | pass |  |
| 1.4.11 non-text | light | thumb vs bg | 3.21 | 3.0 | pass | 55.8 | 45 | pass |  |
| 1.4.11 non-text | light | thumb-hover vs bg | 4.82 | 3.0 | pass | 69.3 | 45 | pass |  |
| 1.4.11 non-text | light | thumb vs surface | 3.49 | 3.0 | pass | 61.6 | 45 | pass |  |
| 1.4.11 non-text | light | thumb-hover vs surface | 5.25 | 3.0 | pass | 75.0 | 45 | pass |  |
| 1.4.11 non-text | light | knob vs accent (switch on) | 4.72 | 3.0 | pass | 77.6 | 45 | pass |  |
| 1.4.11 non-text | light | knob vs border-strong (switch off) | 3.65 | 3.0 | pass | 69.3 | 45 | pass |  |
| 1.4.11 non-text | light | success vs bg | 4.13 | 3.0 | pass | 64.3 | 45 | pass |  |
| 1.4.11 non-text | light | warning vs bg | 4.13 | 3.0 | pass | 64.2 | 45 | pass |  |
| 1.4.11 non-text | light | danger vs bg | 4.11 | 3.0 | pass | 64.0 | 45 | pass |  |
| 2.4.13 focus | light | focus-ring vs bg | 3.04 | 3.0 | pass | 53.6 | 45 | pass |  |
| 2.4.13 focus | light | focus-ring vs surface | 3.30 | 3.0 | pass | 59.4 | 45 | pass |  |
| 2.4.13 focus | light | focus-ring vs raised | 3.36 | 3.0 | pass | 60.7 | 45 | pass |  |
| 2.4.13 focus | light | focus-ring vs accent (2 px gap of bg between) | 1.40 | - | pass | 10.8 | - | pass | not adjacent; no rule |
| exempt | light | disabled-fg on bg | 2.78 | - | pass | 50.4 | - | pass | disabled: exempt from 1.4.3 |
| exempt | light | disabled-fg on disabled-bg | 2.65 | - | pass | 47.3 | - | pass | disabled: exempt from 1.4.3 |
| 1.4.6 AAA body | dark | fg on bg | 14.89 | 7.0 | pass | 93.8 | 75 | pass |  |
| 1.4.6 AAA body | dark | fg on surface | 13.82 | 7.0 | pass | 92.9 | 75 | pass |  |
| 1.4.6 AAA body | dark | fg on raised | 12.85 | 7.0 | pass | 92.0 | 75 | pass |  |
| 1.4.6 AAA body | dark | fg on hover | 11.39 | 7.0 | pass | 90.2 | 75 | pass |  |
| 1.4.6 AAA body | dark | fg on chrome | 15.70 | 7.0 | pass | 94.3 | 75 | pass |  |
| 1.4.6 AAA body | dark | fg on menu-hover | 10.60 | 7.0 | pass | 89.0 | 75 | pass |  |
| 1.4.6 AAA body | dark | fg on pressed | 10.29 | 7.0 | pass | 88.5 | 75 | pass |  |
| 1.4.3 AA | dark | muted on bg | 9.26 | 4.5 | pass | 64.8 | 60 | pass |  |
| 1.4.3 AA | dark | muted on surface | 8.60 | 4.5 | pass | 63.9 | 60 | pass |  |
| 1.4.3 AA | dark | muted on raised | 7.99 | 4.5 | pass | 63.0 | 60 | pass |  |
| 1.4.3 AA | dark | muted on hover | 7.09 | 4.5 | pass | 61.2 | 60 | pass |  |
| 1.4.3 AA | dark | muted on chrome | 9.77 | 4.5 | pass | 65.3 | 60 | pass |  |
| 1.4.3 AA | dark | muted on menu-hover | 6.59 | 4.5 | pass | 60.0 | 60 | pass |  |
| 1.4.3 AA | dark | accent-fg on accent | 5.33 | 4.5 | pass | 80.9 | 60 | pass |  |
| 1.4.3 AA | dark | accent-fg on accent-hover | 4.90 | 4.5 | pass | 78.4 | 60 | pass |  |
| 1.4.3 AA | dark | accent-fg on accent-pressed | 4.54 | 4.5 | pass | 76.1 | 60 | pass |  |
| 1.4.3 AA | dark | selection-fg on selection-bg | 9.68 | 4.5 | pass | 87.1 | 60 | pass |  |
| 1.4.6 AAA | dark | tooltip-fg on tooltip-bg | 12.38 | 7.0 | pass | 84.3 | 75 | pass |  |
| 1.4.3 AA | dark | success-fg on success | 8.61 | 4.5 | pass | 60.3 | 60 | pass |  |
| 1.4.3 AA | dark | warning-fg on warning | 8.65 | 4.5 | pass | 60.5 | 60 | pass |  |
| 1.4.3 AA | dark | danger-fg on danger | 8.61 | 4.5 | pass | 60.4 | 60 | pass |  |
| 1.4.11 non-text | dark | border-strong (entry, check, radio, slider track) vs bg | 3.97 | 3.0 | pass | 29.5 | 45 | fail |  |
| 1.4.11 non-text | dark | border-strong (entry, check, radio, slider track) vs surface | 3.69 | 3.0 | pass | 28.7 | 45 | fail |  |
| 1.4.11 non-text | dark | border-strong (entry, check, radio, slider track) vs raised | 3.43 | 3.0 | pass | 27.7 | 45 | fail |  |
| 1.4.11 non-text | dark | border-strong (entry, check, radio, slider track) vs hover | 3.04 | 3.0 | pass | 26.0 | 45 | fail |  |
| 1.4.11 non-text | dark | border-strong (entry, check, radio, slider track) vs track | 3.52 | 3.0 | pass | 28.1 | 45 | fail |  |
| plain border | dark | border (separator) vs bg | 1.74 | 1.5 | pass | 7.7 | - | pass | decorative |
| plain border | dark | border (separator) vs surface | 1.61 | 1.5 | pass | 0.0 | - | pass | decorative |
| plain border | dark | border (separator) vs raised | 1.50 | 1.5 | pass | 0.0 | - | pass | decorative |
| 1.4.11 non-text | dark | accent (tab marker, segmented, checked box) vs bg | 3.27 | 3.0 | pass | 23.8 | 45 | fail |  |
| 1.4.11 non-text | dark | accent (tab marker, segmented, checked box) vs surface | 3.04 | 3.0 | pass | 23.0 | 45 | fail |  |
| 1.4.11 non-text | dark | accent-hover vs bg | 3.56 | 3.0 | pass | 26.4 | 45 | fail |  |
| 1.4.11 non-text | dark | accent-pressed vs bg | 3.84 | 3.0 | pass | 28.7 | 45 | fail |  |
| 1.4.11 non-text | dark | thumb vs track | 3.04 | 3.0 | pass | 23.6 | 45 | fail |  |
| 1.4.11 non-text | dark | thumb-hover vs track | 4.56 | 3.0 | pass | 37.1 | 45 | fail |  |
| 1.4.11 non-text | dark | thumb vs bg | 3.44 | 3.0 | pass | 25.0 | 45 | fail |  |
| 1.4.11 non-text | dark | thumb-hover vs bg | 5.15 | 3.0 | pass | 38.6 | 45 | fail |  |
| 1.4.11 non-text | dark | thumb vs surface | 3.19 | 3.0 | pass | 24.2 | 45 | fail |  |
| 1.4.11 non-text | dark | thumb-hover vs surface | 4.78 | 3.0 | pass | 37.7 | 45 | fail |  |
| 1.4.11 non-text | dark | knob vs accent (switch on) | 4.67 | 3.0 | pass | 71.1 | 45 | pass |  |
| 1.4.11 non-text | dark | knob vs border-strong (switch off) | 3.85 | 3.0 | pass | 65.4 | 45 | pass |  |
| 1.4.11 non-text | dark | success vs bg | 8.09 | 3.0 | pass | 58.1 | 45 | pass |  |
| 1.4.11 non-text | dark | warning vs bg | 8.13 | 3.0 | pass | 58.3 | 45 | pass |  |
| 1.4.11 non-text | dark | danger vs bg | 8.10 | 3.0 | pass | 58.1 | 45 | pass |  |
| 2.4.13 focus | dark | focus-ring vs bg | 10.72 | 3.0 | pass | 73.0 | 45 | pass |  |
| 2.4.13 focus | dark | focus-ring vs surface | 9.95 | 3.0 | pass | 72.1 | 45 | pass |  |
| 2.4.13 focus | dark | focus-ring vs raised | 9.25 | 3.0 | pass | 71.1 | 45 | pass |  |
| 2.4.13 focus | dark | focus-ring vs accent | 3.28 | 3.0 | pass | 48.3 | 45 | pass |  |
| 2.4.13 focus | dark | focus-ring vs accent-hover | 3.01 | 3.0 | pass | 45.8 | 45 | pass |  |
| exempt | dark | disabled-fg on bg | 2.58 | - | pass | 17.1 | - | pass | disabled: exempt from 1.4.3 |
| exempt | dark | disabled-fg on disabled-bg | 2.34 | - | pass | 15.9 | - | pass | disabled: exempt from 1.4.3 |
| 1.4.6 AAA body | hc-light | fg on bg | 19.61 | 7.0 | pass | 104.1 | 75 | pass |  |
| 1.4.6 AAA body | hc-light | fg on surface | 19.99 | 7.0 | pass | 105.4 | 75 | pass |  |
| 1.4.6 AAA body | hc-light | fg on raised | 19.99 | 7.0 | pass | 105.4 | 75 | pass |  |
| 1.4.6 AAA body | hc-light | fg on hover | 17.38 | 7.0 | pass | 95.9 | 75 | pass |  |
| 1.4.6 AAA body | hc-light | fg on chrome | 19.61 | 7.0 | pass | 104.1 | 75 | pass |  |
| 1.4.6 AAA body | hc-light | fg on menu-hover | 17.38 | 7.0 | pass | 95.9 | 75 | pass |  |
| 1.4.6 AAA body | hc-light | fg on pressed | 16.46 | 7.0 | pass | 92.4 | 75 | pass |  |
| 1.4.6 AAA | hc-light | muted on bg | 7.94 | 7.0 | pass | 86.4 | 60 | pass |  |
| 1.4.6 AAA | hc-light | muted on surface | 8.09 | 7.0 | pass | 87.7 | 60 | pass |  |
| 1.4.6 AAA | hc-light | muted on raised | 8.09 | 7.0 | pass | 87.7 | 60 | pass |  |
| 1.4.6 AAA | hc-light | muted on hover | 7.04 | 7.0 | pass | 78.2 | 60 | pass |  |
| 1.4.6 AAA | hc-light | muted on chrome | 7.94 | 7.0 | pass | 86.4 | 60 | pass |  |
| 1.4.6 AAA | hc-light | muted on menu-hover | 7.04 | 7.0 | pass | 78.2 | 60 | pass |  |
| 1.4.6 AAA | hc-light | accent-fg on accent | 7.06 | 7.0 | pass | 88.3 | 60 | pass |  |
| 1.4.6 AAA | hc-light | accent-fg on accent-hover | 8.22 | 7.0 | pass | 91.8 | 60 | pass |  |
| 1.4.6 AAA | hc-light | accent-fg on accent-pressed | 9.54 | 7.0 | pass | 95.0 | 60 | pass |  |
| 1.4.6 AAA | hc-light | selection-fg on selection-bg | 7.06 | 7.0 | pass | 88.3 | 60 | pass |  |
| 1.4.6 AAA | hc-light | tooltip-fg on tooltip-bg | 19.61 | 7.0 | pass | 105.8 | 75 | pass |  |
| 1.4.6 AAA | hc-light | success-fg on success | 7.02 | 7.0 | pass | 88.2 | 60 | pass |  |
| 1.4.6 AAA | hc-light | warning-fg on warning | 7.02 | 7.0 | pass | 88.2 | 60 | pass |  |
| 1.4.6 AAA | hc-light | danger-fg on danger | 7.08 | 7.0 | pass | 88.3 | 60 | pass |  |
| 1.4.11 non-text | hc-light | border-strong (entry, check, radio, slider track) vs bg | 5.10 | 4.5 | pass | 74.2 | 45 | pass |  |
| 1.4.11 non-text | hc-light | border-strong (entry, check, radio, slider track) vs surface | 5.20 | 4.5 | pass | 75.5 | 45 | pass |  |
| 1.4.11 non-text | hc-light | border-strong (entry, check, radio, slider track) vs raised | 5.20 | 4.5 | pass | 75.5 | 45 | pass |  |
| 1.4.11 non-text | hc-light | border-strong (entry, check, radio, slider track) vs hover | 4.52 | 4.5 | pass | 66.0 | 45 | pass |  |
| 1.4.11 non-text | hc-light | border-strong (entry, check, radio, slider track) vs track | 5.10 | 4.5 | pass | 74.2 | 45 | pass |  |
| plain border | hc-light | border (separator) vs bg | 4.54 | 4.5 | pass | 70.5 | - | pass |  |
| plain border | hc-light | border (separator) vs surface | 4.62 | 4.5 | pass | 71.9 | - | pass |  |
| plain border | hc-light | border (separator) vs raised | 4.62 | 4.5 | pass | 71.9 | - | pass |  |
| 1.4.11 non-text | hc-light | accent (tab marker, segmented, checked box) vs bg | 6.99 | 3.0 | pass | 82.7 | 45 | pass |  |
| 1.4.11 non-text | hc-light | accent (tab marker, segmented, checked box) vs surface | 7.12 | 3.0 | pass | 84.1 | 45 | pass |  |
| 1.4.11 non-text | hc-light | accent-hover vs bg | 8.13 | 3.0 | pass | 86.5 | 45 | pass |  |
| 1.4.11 non-text | hc-light | accent-pressed vs bg | 9.44 | 3.0 | pass | 90.1 | 45 | pass |  |
| 1.4.11 non-text | hc-light | thumb vs track | 4.54 | 4.5 | pass | 70.5 | 45 | pass |  |
| 1.4.11 non-text | hc-light | thumb-hover vs track | 6.93 | 4.5 | pass | 82.9 | 45 | pass |  |
| 1.4.11 non-text | hc-light | thumb vs bg | 4.54 | 4.5 | pass | 70.5 | 45 | pass |  |
| 1.4.11 non-text | hc-light | thumb-hover vs bg | 6.93 | 4.5 | pass | 82.9 | 45 | pass |  |
| 1.4.11 non-text | hc-light | thumb vs surface | 4.62 | 4.5 | pass | 71.9 | 45 | pass |  |
| 1.4.11 non-text | hc-light | thumb-hover vs surface | 7.06 | 4.5 | pass | 84.2 | 45 | pass |  |
| 1.4.11 non-text | hc-light | knob vs accent (switch on) | 7.12 | 3.0 | pass | 88.9 | 45 | pass |  |
| 1.4.11 non-text | hc-light | knob vs border-strong (switch off) | 5.19 | 3.0 | pass | 80.7 | 45 | pass |  |
| 1.4.11 non-text | hc-light | success vs bg | 6.94 | 3.0 | pass | 82.6 | 45 | pass |  |
| 1.4.11 non-text | hc-light | warning vs bg | 6.94 | 3.0 | pass | 82.6 | 45 | pass |  |
| 1.4.11 non-text | hc-light | danger vs bg | 7.00 | 3.0 | pass | 82.7 | 45 | pass |  |
| 2.4.13 focus | hc-light | focus-ring vs bg | 10.58 | 7.0 | pass | 92.8 | 45 | pass |  |
| 2.4.13 focus | hc-light | focus-ring vs surface | 10.78 | 7.0 | pass | 94.2 | 45 | pass |  |
| 2.4.13 focus | hc-light | focus-ring vs raised | 10.78 | 7.0 | pass | 94.2 | 45 | pass |  |
| 2.4.13 focus | hc-light | focus-ring vs accent (2 px gap of bg between) | 1.51 | 1.5 | pass | 8.1 | - | pass | not adjacent; kept apart |
| 1.4.3 AA | hc-light | disabled-fg on bg | 5.10 | 4.5 | pass | 74.2 | - | pass |  |
| 1.4.3 AA | hc-light | disabled-fg on disabled-bg | 5.10 | 4.5 | pass | 74.2 | - | pass |  |
| 1.4.6 AAA body | hc-dark | fg on bg | 19.10 | 7.0 | pass | 104.6 | 75 | pass |  |
| 1.4.6 AAA body | hc-dark | fg on surface | 18.88 | 7.0 | pass | 104.5 | 75 | pass |  |
| 1.4.6 AAA body | hc-dark | fg on raised | 18.61 | 7.0 | pass | 104.4 | 75 | pass |  |
| 1.4.6 AAA body | hc-dark | fg on hover | 14.86 | 7.0 | pass | 101.9 | 75 | pass |  |
| 1.4.6 AAA body | hc-dark | fg on chrome | 19.10 | 7.0 | pass | 104.6 | 75 | pass |  |
| 1.4.6 AAA body | hc-dark | fg on menu-hover | 14.86 | 7.0 | pass | 101.9 | 75 | pass |  |
| 1.4.6 AAA body | hc-dark | fg on pressed | 13.01 | 7.0 | pass | 100.0 | 75 | pass |  |
| 1.4.6 AAA | hc-dark | muted on bg | 12.92 | 7.0 | pass | 78.0 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | muted on surface | 12.77 | 7.0 | pass | 77.9 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | muted on raised | 12.59 | 7.0 | pass | 77.8 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | muted on hover | 10.05 | 7.0 | pass | 75.3 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | muted on chrome | 12.92 | 7.0 | pass | 78.0 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | muted on menu-hover | 10.05 | 7.0 | pass | 75.3 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | accent-fg on accent | 8.56 | 7.0 | pass | 60.0 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | accent-fg on accent-hover | 7.72 | 7.0 | pass | 55.3 | 60 | fail |  |
| 1.4.6 AAA | hc-dark | accent-fg on accent-pressed | 7.02 | 7.0 | pass | 51.3 | 60 | fail |  |
| 1.4.6 AAA | hc-dark | selection-fg on selection-bg | 8.56 | 7.0 | pass | 60.0 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | tooltip-fg on tooltip-bg | 19.32 | 7.0 | pass | 103.0 | 75 | pass |  |
| 1.4.6 AAA | hc-dark | success-fg on success | 11.58 | 7.0 | pass | 75.2 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | warning-fg on warning | 11.55 | 7.0 | pass | 75.1 | 60 | pass |  |
| 1.4.6 AAA | hc-dark | danger-fg on danger | 11.59 | 7.0 | pass | 75.2 | 60 | pass |  |
| 1.4.11 non-text | hc-dark | border-strong (entry, check, radio, slider track) vs bg | 6.67 | 4.5 | pass | 45.1 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | border-strong (entry, check, radio, slider track) vs surface | 6.59 | 4.5 | pass | 45.1 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | border-strong (entry, check, radio, slider track) vs raised | 6.50 | 4.5 | pass | 45.0 | 45 | fail |  |
| 1.4.11 non-text | hc-dark | border-strong (entry, check, radio, slider track) vs hover | 5.19 | 4.5 | pass | 42.5 | 45 | fail |  |
| 1.4.11 non-text | hc-dark | border-strong (entry, check, radio, slider track) vs track | 6.67 | 4.5 | pass | 45.1 | 45 | pass |  |
| plain border | hc-dark | border (separator) vs bg | 4.65 | 4.5 | pass | 31.9 | - | pass |  |
| plain border | hc-dark | border (separator) vs surface | 4.60 | 4.5 | pass | 31.9 | - | pass |  |
| plain border | hc-dark | border (separator) vs raised | 4.53 | 4.5 | pass | 31.8 | - | pass |  |
| 1.4.11 non-text | hc-dark | accent (tab marker, segmented, checked box) vs bg | 9.04 | 3.0 | pass | 58.8 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | accent (tab marker, segmented, checked box) vs surface | 8.94 | 3.0 | pass | 58.7 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | accent-hover vs bg | 8.15 | 3.0 | pass | 53.9 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | accent-pressed vs bg | 7.42 | 3.0 | pass | 49.8 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | thumb vs track | 6.67 | 4.5 | pass | 45.1 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | thumb-hover vs track | 9.61 | 4.5 | pass | 61.7 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | thumb vs bg | 6.67 | 4.5 | pass | 45.1 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | thumb-hover vs bg | 9.61 | 4.5 | pass | 61.7 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | thumb vs surface | 6.59 | 4.5 | pass | 45.1 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | thumb-hover vs surface | 9.50 | 4.5 | pass | 61.6 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | knob vs accent (switch on) | 9.14 | 3.0 | pass | 60.6 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | knob vs border-strong (switch off) | 6.74 | 3.0 | pass | 47.4 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | success vs bg | 12.24 | 3.0 | pass | 74.9 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | warning vs bg | 12.21 | 3.0 | pass | 74.8 | 45 | pass |  |
| 1.4.11 non-text | hc-dark | danger vs bg | 12.24 | 3.0 | pass | 74.9 | 45 | pass |  |
| 2.4.13 focus | hc-dark | focus-ring vs bg | 13.57 | 7.0 | pass | 81.1 | 45 | pass |  |
| 2.4.13 focus | hc-dark | focus-ring vs surface | 13.41 | 7.0 | pass | 81.0 | 45 | pass |  |
| 2.4.13 focus | hc-dark | focus-ring vs raised | 13.22 | 7.0 | pass | 80.9 | 45 | pass |  |
| 2.4.13 focus | hc-dark | focus-ring vs accent (2 px gap of bg between) | 1.50 | 1.5 | pass | 21.3 | - | pass | not adjacent; kept apart |
| 1.4.3 AA | hc-dark | disabled-fg on bg | 5.79 | 4.5 | pass | 39.6 | - | pass |  |
| 1.4.3 AA | hc-dark | disabled-fg on disabled-bg | 5.79 | 4.5 | pass | 39.6 | - | pass |  |
