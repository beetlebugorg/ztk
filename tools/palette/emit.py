# SPDX-License-Identifier: BSD-2-Clause
"""Write palette.md, palette.css, palette.tcl, palette.html from check.json.
Run: python3 -I emit.py DIR"""
import json, sys, os, re, html

D = sys.argv[1] if len(sys.argv) > 1 else '.'
J = json.load(open(os.path.join(D, 'check.json')))
S, LCH, CK, SUM = J['sets'], J['lch'], J['checks'], J['summary']
NAMES = ['light', 'dark', 'hc-light', 'hc-dark']

def s2lin(x): return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4
def rgb(x): return tuple(int(x[i:i + 2], 16) / 255 for i in (1, 3, 5))
def lum(x):
    r, g, b = [s2lin(v) for v in rgb(x)]
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
def cr(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)
def apca(t, b):
    def ys(x):
        r, g, bb = rgb(x)
        y = 0.2126729 * r ** 2.4 + 0.7151522 * g ** 2.4 + 0.0721750 * bb ** 2.4
        return y + (0.022 - y) ** 1.414 if y < 0.022 else y
    yt, yb = ys(t), ys(b)
    if abs(yb - yt) < 0.0005: return 0.0
    if yb > yt:
        s = (yb ** 0.56 - yt ** 0.57) * 1.14
        return 0 if s < 0.1 else (s - 0.027) * 100
    s = (yb ** 0.65 - yt ** 0.62) * 1.14
    return 0 if s > -0.1 else (s + 0.027) * 100
def over(fg_rgba, bg):
    m = re.match(r'rgba\((\d+), (\d+), (\d+), ([\d.]+)\)', fg_rgba)
    r, g, b, a = int(m[1]), int(m[2]), int(m[3]), float(m[4])
    br = [int(bg[i:i + 2], 16) for i in (1, 3, 5)]
    return '#' + ''.join('%02x' % int(c * a + d * (1 - a) + 0.5) for c, d in zip((r, g, b), br))

# token -> (against, kind)
KEY = {
    'bg': ('fg', 'fg on it'), 'surface': ('fg', 'fg on it'), 'raised': ('fg', 'fg on it'),
    'chrome': ('fg', 'fg on it'), 'hover': ('fg', 'fg on it'), 'pressed': ('fg', 'fg on it'),
    'track': ('thumb', 'thumb on it'), 'fg': ('bg', 'on bg'), 'muted': ('bg', 'on bg'),
    'border': ('bg', 'vs bg'), 'border-strong': ('bg', 'vs bg'), 'accent': ('bg', 'vs bg'),
    'accent-hover': ('accent-fg', 'accent-fg on it'), 'accent-pressed': ('accent-fg', 'accent-fg on it'),
    'accent-fg': ('accent', 'on accent'), 'focus-ring': ('accent', 'vs accent'),
    'selection-bg': ('selection-fg', 'selection-fg on it'), 'selection-fg': ('selection-bg', 'on selection-bg'),
    'disabled-fg': ('bg', 'on bg (exempt)'), 'disabled-bg': ('disabled-fg', 'disabled-fg on it'),
    'menu-bg': ('fg', 'fg on it'), 'menu-hover': ('fg', 'fg on it'),
    'tooltip-bg': ('tooltip-fg', 'tooltip-fg on it'), 'tooltip-fg': ('tooltip-bg', 'on tooltip-bg'),
    'thumb': ('track', 'vs track'), 'thumb-hover': ('track', 'vs track'), 'knob': ('accent', 'vs accent'),
    'success': ('bg', 'vs bg'), 'success-fg': ('success', 'on success'),
    'warning': ('bg', 'vs bg'), 'warning-fg': ('warning', 'on warning'),
    'danger': ('bg', 'vs bg'), 'danger-fg': ('danger', 'on danger'),
}
TOK = [k for k in S['light'] if k not in ('white', 'ink')]
ORDER = ['bg', 'surface', 'raised', 'chrome', 'hover', 'pressed', 'track', 'fg', 'muted', 'border',
         'border-strong', 'accent', 'accent-hover', 'accent-pressed', 'accent-fg', 'accent-soft',
         'focus-ring', 'selection-bg', 'selection-fg', 'disabled-fg', 'disabled-bg', 'menu-bg',
         'menu-hover', 'tooltip-bg', 'tooltip-fg', 'thumb', 'thumb-hover', 'knob', 'success',
         'success-fg', 'warning', 'warning-fg', 'danger', 'danger-fg', 'shadow', 'scrim']

def cell(t, k, n):
    v = t[k]
    if not v.startswith('#'):
        return '`%s`' % v, ''
    if k not in KEY:
        return '`%s`' % v, ''
    o = t[KEY[k][0]]
    L = LCH[n][k]
    return '`%s` (L %.3f)' % (v, L[0]), '%.2f / Lc %.0f' % (cr(v, o), abs(apca(v, o) if not k.endswith('fg') and k not in ('fg', 'muted') else apca(v, o)))

def token_table(a, b):
    rows = ['| Token | %s | %s: WCAG / APCA | %s | %s: WCAG / APCA | Pair |' % (a, a, b, b),
            '|---|---|---|---|---|---|']
    for k in ORDER:
        ca, xa = cell(S[a], k, a)
        cb, xb = cell(S[b], k, b)
        rows.append('| `%s` | %s | %s | %s | %s | %s |' % (k, ca, xa, cb, xb, KEY.get(k, ('', 'alpha over bg'))[1]))
    return '\n'.join(rows)

def rules_table(names):
    rows = ['| Rule | Set | Pair | WCAG | Min | WCAG pass | APCA Lc | Lc min | APCA pass | Note |',
            '|---|---|---|---|---|---|---|---|---|---|']
    for r in CK:
        if r['set'] not in names: continue
        rows.append('| %s | %s | %s | %.2f | %s | %s | %.1f | %s | %s | %s |' % (
            r['rule'], r['set'], r['pair'], r['wcag'], r['wmin'] or '-', 'pass' if r['wpass'] else 'FAIL',
            abs(r['apca']), r['amin'] if r['amin'] else '-', 'pass' if r['apass'] else 'fail', r['note']))
    return '\n'.join(rows)

def rule_summary():
    out = ['| Set | WCAG checks | WCAG fail | APCA checks | APCA below target |', '|---|---|---|---|---|']
    for n in NAMES:
        rs = [r for r in CK if r['set'] == n]
        ap = [r for r in rs if r['amin']]
        out.append('| %s | %d | %d | %d | %d |' % (n, len(rs), sum(not r['wpass'] for r in rs), len(ap), sum(not r['apass'] for r in ap)))
    return '\n'.join(out)

def apca_below(n):
    return ', '.join('%s (Lc %.0f)' % (re.sub(r' \([^)]*\)', '', r['pair']), abs(r['apca'])) for r in CK if r['set'] == n and r['amin'] and not r['apass']) or 'none'

# ---------- mapping ----------
ZTK_MAP = [
    ('--bg', '#f5f5f7', '#1e1e1e', 'bg', ''),
    ('--fg', '#1d1d1f', '#f2f2f2', 'fg', ''),
    ('--muted', '#6e6e73', '#a0a0a5', 'muted', ''),
    ('--accent', '#2563eb', '#4c8dff', 'accent', ''),
    ('--accent-hover', '#1d4ed8', '#6aa0ff', 'accent-hover', 'dark hover stays lighter than the accent'),
    ('--accent-fg', '#ffffff', '#0b1220', 'accent-fg', ''),
    ('--warning', '#f59e0b', '#fbbf24', 'warning', ''),
    ('--danger', '#ef4444', '#f87171', 'danger', ''),
    ('--border', '#c7c7cc', '#48484a', 'border / border-strong', 'separators keep `border`; Entry, Spinbox, Checkbutton and Radiobutton indicators, `Radiobutton.segmented`, Scale trough, TButton outline use `border-strong` (1.4.11)'),
    ('--field-bg', '#ffffff', '#2a2a2c', 'surface', 'name kept as an alias'),
    ('--focus-ring', '#7aa2f7', '#7aa2f7', 'focus-ring', 'one value for each scheme; draw it at `outline-offset: var(--focus-offset)`'),
    ('--knob', '#ffffff', '#f2f2f2', 'knob', ''),
    ('--tip-bg', '#1d1d1f', '#f2f2f2', 'tooltip-bg', 'also the toast'),
    ('--tip-fg', '#f5f5f7', '#1d1d1f', 'tooltip-fg', ''),
    ('--shadow', 'rgba(0,0,0,.22)', 'rgba(0,0,0,.5)', 'shadow', 'tinted with the neutral hue'),
    ('--ring-soft', 'rgba(37,99,235,.2)', 'rgba(76,141,255,.25)', 'accent-soft', 'banner, slider halo'),
    ('--thumb', 'rgba(0,0,0,.38)', 'rgba(255,255,255,.4)', 'thumb', 'solid now, 3:1 vs track'),
    ('--thumb-hover', 'rgba(0,0,0,.55)', 'rgba(255,255,255,.6)', 'thumb-hover', ''),
    ('--track', 'rgba(0,0,0,.05)', 'rgba(255,255,255,.07)', 'track', 'solid now'),
    ('--chrome', '#e8e8ea', '#2c2c2e', 'chrome', 'title bar'),
    ('--chrome-hover', 'rgba(0,0,0,.1)', 'rgba(255,255,255,.14)', 'hover', ''),
    ('--close-fg', '#ffffff', '(light value)', 'danger-fg', ''),
    ('`rgba(0, 0, 0, 0.32)` (line 299)', 'literal', 'literal', 'scrim', 'new token `--scrim`'),
    ('`Radiobutton.segmented:hover` uses `--bg`', '', '', 'hover', ''),
]
TK_MAP = [('bg', 'bg'), ('fg', 'fg'), ('muted', 'muted'), ('accent', 'accent'), ('accentfg', 'accent-fg'),
          ('accenthover', 'accent-hover'), ('border', 'border, and border-strong for -bordercolor of fields and -troughcolor of the scale'),
          ('field', 'surface'), ('ring', 'focus-ring'), ('knob', 'knob'), ('thumb', 'thumb'),
          ('thumbhover', 'thumb-hover'), ('track', 'track'), ('hover', 'hover')]
TK_OLD = {'light': dict(bg='#f5f5f7', fg='#1d1d1f', muted='#6e6e73', accent='#2563eb', accentfg='#ffffff', accenthover='#1d4ed8', border='#c7c7cc', field='#ffffff', ring='#7aa2f7', knob='#ffffff', thumb='#98989a', thumbhover='#6e6e6f', track='#e9e9eb', hover='#ebebed'),
          'dark': dict(bg='#1e1e1e', fg='#f2f2f2', muted='#a0a0a5', accent='#4c8dff', accentfg='#0b1220', accenthover='#6aa0ff', border='#48484a', field='#2a2a2c', ring='#7aa2f7', knob='#f2f2f2', thumb='#787878', thumbhover='#a5a5a5', track='#2e2e2e', hover='#333335')}
C_MAP = [('RoundBorder -background `#ffffff` (lines 115, 140)', 'surface'),
         ('RoundBorder -bordercolor `#c7c7cc` (lines 117, 142)', 'border-strong'),
         ('Indicator -background `#ffffff` (283)', 'surface'),
         ('Indicator -bordercolor `#c7c7cc` (285)', 'border-strong'),
         ('Indicator -selectcolor `#2563eb` (287)', 'accent'),
         ('Indicator -markcolor `#ffffff` (289)', 'accent-fg'),
         ('Pill -background `#999999` (418, switch off)', 'border-strong'),
         ('Pill -background `#ffffff` (462)', 'knob'),
         ('Pill -bordercolor `#c7c7cc` (464)', 'border-strong'),
         ('Chevron -color `#6e6e73` (654)', 'muted')]

def first(v):
    return v.split(',')[0].split(' ')[0]

# ---------- named accents ----------
NO = J['named_out']
def named_table():
    rows = ['| Input | OKLCH in | Set | accent | hover | pressed | accent-fg | ring | selection | fg/accent | ring/accent | ring/bg |',
            '|---|---|---|---|---|---|---|---|---|---|---|---|']
    for nm, x in J['named'].items():
        L, C, h = J['named_lch'][nm]
        for n in NAMES:
            d = NO[nm][n]; b = S[n]
            rows.append('| %s `%s` | %.2f %.3f %.0f | %s | `%s` | `%s` | `%s` | `%s` | `%s` | `%s` | %.2f | %.2f | %.2f |' % (
                nm, x, L, C, h, n, d['accent'], d['accent-hover'], d['accent-pressed'], d['accent-fg'],
                d['focus-ring'], d['selection-bg'], cr(d['accent-fg'], d['accent']), cr(d['focus-ring'], d['accent']),
                cr(d['focus-ring'], b['bg'])))
    return '\n'.join(rows)

near = SUM['nearest']
src_counts = {}
md = []
P = md.append
P('''# A palette of our own for ztk and the Tk modern theme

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
|---|---|---|---|---|''')
for k in ['raised', 'surface', 'bg', 'hover', 'menu-hover', 'track', 'chrome', 'pressed', 'border', 'border-strong', 'thumb', 'disabled-fg', 'muted', 'fg']:
    P('| `%s` | %s |' % (k, ' | '.join('%.3f' % LCH[n][k][0] for n in NAMES)))
P('''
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

''')
P(token_table('light', 'dark'))
P('''
## 4. Accessibility rules: summary

| WCAG 2.2 criterion | What we check | Result |
|---|---|---|
| 1.4.3 Contrast (AA) | `muted`, `accent-fg`, `selection-fg`, status text: 4.5:1 | pass, all sets |
| 1.4.6 Contrast (AAA) | `fg` 7:1 on every text surface, `tooltip-fg` 7:1; HC: all text 7:1 | pass, all sets |
| 1.4.11 Non-text contrast | `border-strong` (entry, spinbox, check box, radio, segmented, slider track, switch track), `accent` (selected tab marker, segmented selection, checked box), `thumb`, `knob`, status fills: 3:1 against each adjacent color; HC 4.5:1 | pass, all sets |
| 2.4.7 Focus visible | each focusable widget draws `focus-ring` | pass (ring rules below) |
| 2.4.11 Focus not obscured | the ring is outside the widget and over `bg`; no token makes it the same as `bg` | pass |
| 2.4.13 Focus appearance (AAA) | ring 2 px (HC 3 px). Light and HC: a 2 px gap of `bg` (`outline-offset`) between ring and control, so the ring is checked against `bg surface raised` only (light 3:1, HC 7:1; HC also 1.5:1 against the accent). Dark: no gap, so 3:1 against `bg surface raised accent accent-hover` | pass, all sets |
| Disabled text | exempt from 1.4.3. Light %.1f:1, dark %.1f:1 on `bg`; HC 4.5:1 or more | noted |
''' % (cr(S['light']['disabled-fg'], S['light']['bg']), cr(S['dark']['disabled-fg'], S['dark']['bg'])) + '''
| APCA (second view) | body Lc 75, muted Lc 60, UI Lc 45 | see below |

''')
P(rule_summary())
P('''
APCA values below the target (WCAG passes for each of them):

''')
for n in NAMES:
    P('- %s: %s.' % (n, apca_below(n)))
P('''
Accepted (owner decision): the dark UI parts stay below Lc 45. WCAG 2.2 is the rule; APCA is a second view. Why dark is below the target: APCA asks much more of light parts on a dark ground than WCAG does. Lc 45 for `border-strong` needs L 0.67 in dark, which makes each entry outline bright. The accent cannot reach Lc 45 in dark: a ring that touches the accent with 3:1, and a white label with 4.5:1 on the accent and on its lighter hover and pressed fills, keep the accent at a relative luminance of about 0.12 to 0.18 (ours: %.3f).''' % (lum(S['dark']['accent']),) + '''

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

Check: `python3 -I gen.py DIR` runs the rule on %d random sRGB accents (seed 20261204) and on the 9 named test accents below, for all 4 sets. It exits with code 1 on any failure. Result: failures %s.

The 9 named test accents are our own inputs: OKLCH L 0.60, C 0.12 (slate: C 0.03), one hue each. They are not the values of any desktop.

''' % (J['n_random'], ', '.join('%s %d' % kv for kv in SUM['accent_failures'].items())))
P(named_table())
P('''
`palette.tcl` has the same rule as the proc `::ttk::theme::modern::accentPalette rgb scheme`. A cross-check runs it in tclsh on the 9 named accents and 40 random accents and compares each value with the Python result.

## 7. Mapping from the current values

### ztk `modern.css`

| Current token | Current light | Current dark | New token | New light | New dark | Note |
|---|---|---|---|---|---|---|''')
for tok, ol, od, new, note in ZTK_MAP:
    k = first(new)
    nl = S['light'].get(k, ''); nd = S['dark'].get(k, '')
    P('| %s | %s | %s | `%s` | `%s` | `%s` | %s |' % (tok if tok.startswith('`') else '`' + tok + '`', ol and '`%s`' % ol, od and '`%s`' % od, new, nl, nd, note))
P('''
New ztk tokens: `--surface --raised --hover --pressed --border-strong --accent-pressed --accent-soft --selection-bg --selection-fg --disabled-fg --disabled-bg --menu-bg --menu-hover --success --success-fg --warning-fg --danger-fg --scrim --focus-width`. `palette.css` keeps every current name, so the current rules work with no change. The changes to rules that 1.4.11 needs: use `--border-strong` for `Entry`, `Spinbox`, the check box and radio indicators, `Radiobutton.segmented`, and the scale trough.

### Tk `modernTheme.tcl`

| Key | Old light | Old dark | New token | New light | New dark |
|---|---|---|---|---|---|''')
for k, new in TK_MAP:
    n0 = first(new)
    P('| `%s` | `%s` | `%s` | %s | `%s` | `%s` |' % (k, TK_OLD['light'][k], TK_OLD['dark'][k], new, S['light'][n0], S['dark'][n0]))
P('''
### Tk `ttkWaylandTheme.c` element defaults

These are the values before the theme sets its options. Use the light values of the new tokens.

| Default | New token | New value |
|---|---|---|''')
for d, new in C_MAP:
    P('| %s | `%s` | `%s` |' % (d, new, S['light'][new]))
P('''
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

''')
P(token_table('hc-light', 'hc-dark'))
P('''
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

The script compares every hex value of the 4 sets with %d values of these sources: ztk and Tk today, Apple system colors and Apple web grays, Tailwind v3 (all 22 hues, 50-950), GNOME/libadwaita and Tango, Material (baseline, M3, 500s, grays, Google UI), Fluent, Radix (gray, slate, and step 9 of several hues), Bootstrap 5, and common editor themes.

- Exact matches: %s.
- The nearest values (OKLab distance; 0.02 is about the smallest step that a person sees next to it):

| Our value | Nearest source value | Source | Distance |
|---|---|---|---|''' % (SUM['sources'], len(SUM['exact_matches']) or 'none'))
for d, v, m, s in near:
    P('| `%s` | `%s` | %s | %.4f |' % (v, m, s, d))
P('''
These near values are near-white and near-gray steps of the warm neutral ramp. The formula makes them. No value came from a source value.

## 11. Open decisions

Decided by the owner:

1. APCA in dark: the UI parts stay at Lc 22 to 39. Accepted; WCAG 2.2 passes.
2. The light focus ring has a 2 px gap (`--focus-offset: 2px`) and is the lightest ring with 3:1 (`%s`). It no longer has a rule against the accent.
3. In dark, `accent-hover` and `accent-pressed` are lighter than `accent`, in the palette, the accent rule, and the Tcl proc.
4. The HC cues of section 5 are part of the spec.
5. `palette.css` has the `prefers-contrast: more` blocks and a `prefers-reduced-motion: reduce` block.

Still open: ztk must support these two media queries (or a theme class), and the Tk theme must read the desktop settings of section 6.

## 12. Every check

''' % S['light']['focus-ring'])
P(rules_table(NAMES))
open(os.path.join(D, 'palette.md'), 'w').write('\n'.join(md) + '\n')

# ---------- CSS ----------
CSS_ALIAS = [('field-bg', 'surface'), ('tip-bg', 'tooltip-bg'), ('tip-fg', 'tooltip-fg'),
             ('ring-soft', 'accent-soft'), ('close-fg', 'danger-fg')]
def css_block(t, indent, extra):
    out = []
    for k in ORDER:
        out.append('%s--%s: %s;' % (indent, k, t[k]))
    out.append('%s/* Old names of modern.css. */' % indent)
    for a, b in CSS_ALIAS:
        out.append('%s--%s: %s;' % (indent, a, t[b]))
    out.append('%s--chrome-hover: %s;' % (indent, t['hover']))
    out += ['%s%s' % (indent, e) for e in extra]
    return '\n'.join(out)
space = ['--radius: 6px;', '--focus-width: 2px;', '--focus-offset: 2px;',
         '/* The spacing scale: the places where a theme of Tk puts space take', '   their size from it (ztk issue 1070). */',
         '--space-1: 2px;', '--space-2: 4px;', '--space-3: 8px;', '--space-4: 12px;', '--space-5: 16px;']
css = ['/* The modern theme. Each color comes from a variable of :root.',
       '   The palette: neutral hue 85, accent hue 222, OKLCH; see palette.md. */',
       ':root {', css_block(S['light'], '  ', space), '}', '',
       '@media (prefers-color-scheme: dark) {', '  :root {', css_block(S['dark'], '    ', ['--focus-offset: 0px;']), '  }', '}', '',
       '/* More contrast: AAA text, 4.5:1 borders, 3 px ring with a 2 px gap. */',
       '@media (prefers-contrast: more) {', '  :root {', css_block(S['hc-light'], '    ', ['--focus-width: 3px;', '--focus-offset: 2px;']), '  }', '}', '',
       '@media (prefers-contrast: more) and (prefers-color-scheme: dark) {', '  :root {', css_block(S['hc-dark'], '    ', ['--focus-width: 3px;', '--focus-offset: 2px;']), '  }', '}', '',
       '/* Reduced motion: no part moves or scales; short fades stay. See palette.md section 9. */',
       '@media (prefers-reduced-motion: reduce) {',
       '  Checkbutton.switch::indicator, Radiobutton::indicator, Scale::slider, TNotebook::indicator {',
       '    transition: none;', '  }',
       '  Dialog, Frame.dialog-scrim {', '    animation: none;', '  }',
       '  Scrollbar::thumb, Scrollbar:scrolling::thumb, Scrollbar:active::thumb {',
       '    transition: none;', '    opacity: 1;', '  }',
       '}', '']
open(os.path.join(D, 'palette.css'), 'w').write('\n'.join(css))

# ---------- Tcl ----------
TK_KEYS = [('bg', 'bg'), ('surface', 'surface'), ('field', 'surface'), ('raised', 'raised'), ('chrome', 'chrome'),
           ('hover', 'hover'), ('pressed', 'pressed'), ('track', 'track'), ('fg', 'fg'), ('muted', 'muted'),
           ('border', 'border'), ('borderstrong', 'border-strong'), ('accent', 'accent'),
           ('accenthover', 'accent-hover'), ('accentpressed', 'accent-pressed'), ('accentfg', 'accent-fg'),
           ('accentsoft', 'accent-soft'), ('ring', 'focus-ring'), ('selectbg', 'selection-bg'),
           ('selectfg', 'selection-fg'), ('disabledfg', 'disabled-fg'), ('disabledbg', 'disabled-bg'),
           ('menubg', 'menu-bg'), ('menuhover', 'menu-hover'), ('tipbg', 'tooltip-bg'), ('tipfg', 'tooltip-fg'),
           ('thumb', 'thumb'), ('thumbhover', 'thumb-hover'), ('knob', 'knob'), ('success', 'success'),
           ('successfg', 'success-fg'), ('warning', 'warning'), ('warningfg', 'warning-fg'), ('danger', 'danger'),
           ('dangerfg', 'danger-fg'), ('white', 'white'), ('ink', 'ink')]
def tcl_set(n):
    t = S[n]
    lines = []
    for k, v in TK_KEYS:
        val = t[v]
        if val.startswith('rgba'):
            val = over(val, t['bg'])
        lines.append('\t    %-14s %s' % (k, val))
    lines.append('\t    %-14s %s' % ('ringwidth', 3 if n.startswith('hc') else 2))
    lines.append('\t    %-14s %s' % ('ringoffset', 0 if n == 'dark' else 2))
    return '\t%s {\n%s\n\t}' % (n, '\n'.join(lines))
tcl = r'''# palette.tcl --
#
# The palette of the modern theme: neutral hue 85, accent hue 222, in
# OKLCH.  See palette.md.  A color with alpha in ztk is here as the color
# over the background.  The theme reads [dict get $palette $scheme key].
#
# accentPalette makes the accent colors from a system accent color.  It
# keeps the hue and chroma of the color and moves only the lightness,
# until each contrast rule passes.

namespace eval ::ttk::theme::modern {
    variable palette {
%s
    }
}

namespace eval ::ttk::theme::modern::okl {
    variable pi [expr {acos(-1.0)}]

    proc lin2s {x} {
        expr {$x <= 0.0031308 ? 12.92 * $x : 1.055 * pow($x, 1 / 2.4) - 0.055}
    }
    proc s2lin {x} {
        expr {$x <= 0.04045 ? $x / 12.92 : pow(($x + 0.055) / 1.055, 2.4)}
    }
    # OKLab to linear sRGB.
    proc lab2lin {L a b} {
        set l_ [expr {$L + 0.3963377774 * $a + 0.2158037573 * $b}]
        set m_ [expr {$L - 0.1055613458 * $a - 0.0638541728 * $b}]
        set s_ [expr {$L - 0.0894841775 * $a - 1.2914855480 * $b}]
        set l [expr {$l_ * $l_ * $l_}]
        set m [expr {$m_ * $m_ * $m_}]
        set s [expr {$s_ * $s_ * $s_}]
        list [expr {4.0767416621 * $l - 3.3077115913 * $m + 0.2309699292 * $s}] \
             [expr {-1.2684380046 * $l + 2.6097574011 * $m - 0.3413193965 * $s}] \
             [expr {-0.0041960863 * $l - 0.7034186147 * $m + 1.7076147010 * $s}]
    }
    proc cbrt {v} {
        expr {$v < 0 ? -pow(-$v, 1.0 / 3) : pow($v, 1.0 / 3)}
    }
    # Hex to OKLCH: a list of L, C, and hue in degrees.
    proc hex2lch {x} {
        variable pi
        scan $x "#%%2x%%2x%%2x" r g b
        set r [s2lin [expr {$r / 255.0}]]
        set g [s2lin [expr {$g / 255.0}]]
        set b [s2lin [expr {$b / 255.0}]]
        set l [cbrt [expr {0.4122214708 * $r + 0.5363325363 * $g + 0.0514459929 * $b}]]
        set m [cbrt [expr {0.2119034982 * $r + 0.6806995451 * $g + 0.1073969566 * $b}]]
        set s [cbrt [expr {0.0883024619 * $r + 0.2817188376 * $g + 0.6299787005 * $b}]]
        set L [expr {0.2104542553 * $l + 0.7936177850 * $m - 0.0040720468 * $s}]
        set A [expr {1.9779984951 * $l - 2.4285922050 * $m + 0.4505937099 * $s}]
        set B [expr {0.0259040371 * $l + 0.7827717662 * $m - 0.8086757660 * $s}]
        set h [expr {fmod(atan2($B, $A) * (180.0 / $pi), 360.0)}]
        if {$h < 0} { set h [expr {$h + 360.0}] }
        list $L [expr {hypot($A, $B)}] $h
    }
    proc lch2lin {L C h} {
        variable pi
        set hr [expr {$h * ($pi / 180.0)}]
        lab2lin $L [expr {$C * cos($hr)}] [expr {$C * sin($hr)}]
    }
    proc ingamut {rgb} {
        foreach v $rgb {
            if {$v < -1e-6 || $v > 1 + 1e-6} { return 0 }
        }
        return 1
    }
    # OKLCH to hex.  Out of gamut: keep L and hue, cut the chroma.
    proc oklch {L C h} {
        set rgb [lch2lin $L $C $h]
        if {![ingamut $rgb]} {
            set lo 0.0
            set hi $C
            for {set i 0} {$i < 24} {incr i} {
                set mid [expr {($lo + $hi) / 2}]
                if {[ingamut [lch2lin $L $mid $h]]} { set lo $mid } else { set hi $mid }
            }
            set rgb [lch2lin $L $lo $h]
        }
        set out #
        foreach v $rgb {
            set v [lin2s [expr {min(1.0, max(0.0, $v))}]]
            append out [format %%02x [expr {int(min(1.0, max(0.0, $v)) * 255 + 0.5)}]]
        }
        return $out
    }
    # WCAG 2.x relative luminance and contrast ratio.
    proc lum {x} {
        scan $x "#%%2x%%2x%%2x" r g b
        expr {0.2126 * [s2lin [expr {$r / 255.0}]] + 0.7152 * [s2lin [expr {$g / 255.0}]]
              + 0.0722 * [s2lin [expr {$b / 255.0}]]}
    }
    proc cr {a b} {
        set la [lum $a]
        set lb [lum $b]
        if {$la < $lb} { lassign [list $lb $la] la lb }
        expr {($la + 0.05) / ($lb + 0.05)}
    }
    proc step {L d} {
        expr {round(($L + $d) * 10000) / 10000.0}
    }
}

# accentPalette --
#
#	Makes the accent colors of one scheme from a system accent color.
#	rgb: "#rrggbb".  scheme: light, dark, hc-light, or hc-dark.
#	Returns a dict: accent accenthover accentpressed accentfg ring
#	selectbg selectfg.  Gives an error if no lightness passes.

proc ::ttk::theme::modern::accentPalette {rgb {scheme light}} {
    variable palette
    namespace path [list [namespace current]::okl]
    set base [dict get $palette $scheme]
    foreach k {bg surface raised fg white ink} { set $k [dict get $base $k] }
    set hc [string match hc-* $scheme]
    set dark [string match *dark $scheme]
    lassign [okl::hex2lch $rgb] Lu Cu h
    # Hover and pressed: darker in light and in HC, lighter in dark.
    lassign [dict get {light {-0.035 -0.07} dark {0.02 0.04}
        hc-light {-0.035 -0.07} hc-dark {-0.03 -0.055}} $scheme] dH dP
    # A 2 px gap of bg between ring and control: light and HC.
    set gap [expr {$scheme ne "dark"}]
    set fgmin [expr {$hc ? 7.0 : 4.5}]
    set grid {}
    for {set i 0} {$i < 313} {incr i} {
        lappend grid [expr {round((0.20 + $i * 0.0025) * 10000) / 10000.0}]
    }
    set n [llength $grid]
    set i0 0
    set best Inf
    for {set i 0} {$i < $n} {incr i} {
        set d [expr {abs([lindex $grid $i] - $Lu)}]
        if {$d < $best} { set best $d; set i0 $i }
    }
    set order [list $i0]
    for {set d 1} {$d < $n} {incr d} {
        if {$i0 - $d >= 0} { lappend order [expr {$i0 - $d}] }
        if {$i0 + $d < $n} { lappend order [expr {$i0 + $d}] }
    }
    foreach i $order {
        set L [lindex $grid $i]
        set a [okl::oklch $L $Cu $h]
        set ah [okl::oklch [expr {$L + $dH}] $Cu $h]
        set ap [okl::oklch [expr {$L + $dP}] $Cu $h]
        if {[okl::cr $a $bg] < 3 || [okl::cr $a $surface] < 3
                || [okl::cr $ah $bg] < 3 || [okl::cr $ap $bg] < 3} {
            continue
        }
        foreach fg [list $white $ink] {
            if {[okl::cr $fg $a] < $fgmin || [okl::cr $fg $ah] < $fgmin
                    || [okl::cr $fg $ap] < $fgmin} {
                continue
            }
            # The ring.  With a gap and no HC: the lightest that passes.
            # Else from L outward: darker first in light, lighter first
            # in dark.
            set vs [list $bg $surface $raised]
            if {!$gap} { lappend vs $a $ah }
            set rmin [expr {$hc ? 7.0 : 3.0}]
            set ring {}
            for {set d 1} {$d < $n && $ring eq {}} {incr d} {
                if {$gap && !$hc} {
                    set js {}
                    for {set j [expr {$n - 1}]} {$j >= 0} {incr j -1} { lappend js $j }
                    set d $n
                } else {
                    set js [expr {$dark ? [list [expr {$i + $d}] [expr {$i - $d}]]
                                        : [list [expr {$i - $d}] [expr {$i + $d}]]}]
                }
                foreach j $js {
                    if {$j < 0 || $j >= $n} { continue }
                    set r [okl::oklch [lindex $grid $j] $Cu $h]
                    set ok 1
                    foreach v $vs {
                        if {[okl::cr $r $v] < $rmin} { set ok 0; break }
                    }
                    if {$ok && $hc && [okl::cr $r $a] < 1.5} { set ok 0 }
                    if {$ok} { set ring $r; break }
                }
            }
            if {$ring eq {}} { continue }
            if {$hc} {
                set sel $a
                set sfg $fg
            } else {
                set Cs [expr {min($Cu, 0.05)}]
                set Ls [expr {$dark ? 0.34 : 0.88}]
                set sel {}
                while {$Ls > 0.05 && $Ls < 0.99} {
                    set s [okl::oklch $Ls $Cs $h]
                    if {[okl::cr $fg_ $s] >= 7} { set sel $s; break }
                    set Ls [okl::step $Ls [expr {$dark ? 0.0025 : -0.0025}]]
                }
                set sfg $fg_
            }
            return [dict create accent $a accenthover $ah accentpressed $ap \
                    accentfg $fg ring $ring selectbg $sel selectfg $sfg]
        }
    }
    return -code error "no lightness of $rgb passes the rules of $scheme"
}
''' % '\n'.join(tcl_set(n) for n in NAMES)
tcl = tcl.replace('$fg_', '$basefg').replace("foreach k {bg surface raised fg white ink} { set $k [dict get $base $k] }",
                  "foreach k {bg surface raised white ink} { set $k [dict get $base $k] }\n    set basefg [dict get $base fg]")
tcl = tcl.replace("    namespace path [list [namespace current]::okl]\n", "")
open(os.path.join(D, 'palette.tcl'), 'w').write(tcl)

# ---------- HTML ----------
def vars_css(cls, t, fw, off):
    return '.%s{%s--focus-width:%dpx;--focus-offset:%dpx}' % (cls, ''.join('--%s:%s;' % (k, t[k]) for k in ORDER), fw, off)
# Today's values: ztk modern.css (origin/main) and the Tk theme (wl-render-theme).
# Tokens that do not exist today take the value that today's rules use.
BEFORE = {
 'before-light': {'bg': '#f5f5f7', 'surface': '#ffffff', 'raised': '#ffffff', 'chrome': '#e8e8ea', 'hover': '#ebebed',
   'pressed': '#e9e9eb', 'track': 'rgba(0, 0, 0, 0.05)', 'fg': '#1d1d1f', 'muted': '#6e6e73', 'border': '#c7c7cc',
   'border-strong': '#c7c7cc', 'accent': '#2563eb', 'accent-hover': '#1d4ed8', 'accent-pressed': '#1d4ed8',
   'accent-fg': '#ffffff', 'accent-soft': 'rgba(37, 99, 235, 0.2)', 'focus-ring': '#7aa2f7', 'selection-bg': '#2563eb',
   'selection-fg': '#ffffff', 'disabled-fg': '#6e6e73', 'disabled-bg': '#f5f5f7', 'menu-bg': '#ffffff',
   'menu-hover': '#ebebed', 'tooltip-bg': '#1d1d1f', 'tooltip-fg': '#f5f5f7', 'thumb': 'rgba(0, 0, 0, 0.38)',
   'thumb-hover': 'rgba(0, 0, 0, 0.55)', 'knob': '#ffffff', 'success': '#c7c7cc', 'success-fg': '#1d1d1f',
   'warning': '#f59e0b', 'warning-fg': '#ffffff', 'danger': '#ef4444', 'danger-fg': '#ffffff',
   'shadow': 'rgba(0, 0, 0, 0.22)', 'scrim': 'rgba(0, 0, 0, 0.32)'},
 'before-dark': {'bg': '#1e1e1e', 'surface': '#2a2a2c', 'raised': '#2a2a2c', 'chrome': '#2c2c2e', 'hover': '#333335',
   'pressed': '#2e2e2e', 'track': 'rgba(255, 255, 255, 0.07)', 'fg': '#f2f2f2', 'muted': '#a0a0a5', 'border': '#48484a',
   'border-strong': '#48484a', 'accent': '#4c8dff', 'accent-hover': '#6aa0ff', 'accent-pressed': '#6aa0ff',
   'accent-fg': '#0b1220', 'accent-soft': 'rgba(76, 141, 255, 0.25)', 'focus-ring': '#7aa2f7', 'selection-bg': '#4c8dff',
   'selection-fg': '#0b1220', 'disabled-fg': '#a0a0a5', 'disabled-bg': '#1e1e1e', 'menu-bg': '#2a2a2c',
   'menu-hover': '#333335', 'tooltip-bg': '#f2f2f2', 'tooltip-fg': '#1d1d1f', 'thumb': 'rgba(255, 255, 255, 0.4)',
   'thumb-hover': 'rgba(255, 255, 255, 0.6)', 'knob': '#f2f2f2', 'success': '#48484a', 'success-fg': '#f2f2f2',
   'warning': '#fbbf24', 'warning-fg': '#ffffff', 'danger': '#f87171', 'danger-fg': '#ffffff',
   'shadow': 'rgba(0, 0, 0, 0.5)', 'scrim': 'rgba(0, 0, 0, 0.32)'}}
ALLSETS = dict(S); ALLSETS.update(BEFORE)
CL = {'light': 's-light', 'dark': 's-dark', 'hc-light': 's-hcl', 'hc-dark': 's-hcd', 'before-light': 's-bl', 'before-dark': 's-bd'}
TITLE = {'light': 'After: light', 'dark': 'After: dark', 'hc-light': 'After: high contrast, light', 'hc-dark': 'After: high contrast, dark', 'before-light': 'Before: light', 'before-dark': 'Before: dark'}
OFF = {'light': 2, 'dark': 0, 'hc-light': 2, 'hc-dark': 2, 'before-light': 0, 'before-dark': 0}
style = '\n'.join(vars_css(CL[n], ALLSETS[n], 3 if n.startswith('hc') else 2, OFF[n]) for n in ALLSETS) + '''
*{box-sizing:border-box}
body{margin:0;font:13px/1.4 system-ui,sans-serif;background:#888;color:#111}
header{padding:16px 20px;background:#ddd}
header h1{margin:0 0 4px;font-size:18px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(520px,1fr));gap:0}
.panel{background:var(--bg);color:var(--fg);padding:16px 20px 24px}
.panel h2{margin:0 0 12px;font-size:15px}
.row{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin:10px 0}
.lbl{color:var(--muted);width:100%;font-size:12px;margin-top:8px}
.btn{font:inherit;padding:5px 14px;border-radius:6px;border:1px solid var(--border-strong);background:var(--surface);color:var(--fg)}
.btn.hov{background:var(--hover)}.btn.prs{background:var(--pressed)}
.btn.acc{background:var(--accent);border-color:var(--accent);color:var(--accent-fg)}
.btn.acc.hov{background:var(--accent-hover);border-color:var(--accent-hover)}
.btn.acc.prs{background:var(--accent-pressed);border-color:var(--accent-pressed)}
.btn.dis{color:var(--disabled-fg);background:var(--disabled-bg);border-color:var(--border)}
.s-hcl .btn.dis,.s-hcd .btn.dis{border-style:dashed;border-color:var(--disabled-fg)}
.focus{outline:var(--focus-width) solid var(--focus-ring);outline-offset:var(--focus-offset)}
h2.part{margin:0;padding:14px 20px 6px;font-size:16px;background:#ddd}
.entry{display:inline-block;min-width:160px;padding:5px 8px;border-radius:6px;border:1px solid var(--border-strong);background:var(--surface);color:var(--fg)}
.entry .ph{color:var(--muted)}
.sel{background:var(--selection-bg);color:var(--selection-fg)}
.menu{background:var(--menu-bg);border:1px solid var(--border);border-radius:6px;padding:4px;min-width:170px;box-shadow:0 4px 14px var(--shadow)}
.menu div{padding:4px 10px;border-radius:4px}
.menu .mh{background:var(--menu-hover)}
.menu .d{color:var(--disabled-fg)}.menu hr{border:0;border-top:1px solid var(--border);margin:4px 0}
.menu .k{float:right;color:var(--muted)}
.seg{display:inline-flex;border:1px solid var(--border-strong);border-radius:6px;overflow:hidden}
.seg span{padding:5px 14px;background:var(--surface);border-right:1px solid var(--border-strong)}
.seg span:last-child{border-right:0}
.seg .on{background:var(--accent);color:var(--accent-fg)}
.s-hcl .seg .on::before,.s-hcd .seg .on::before{content:"\\2713 "}
.tabs{display:flex;gap:2px;border-bottom:1px solid var(--border)}
.tabs span{padding:6px 12px;color:var(--muted);border-bottom:2px solid transparent;margin-bottom:-1px}
.tabs .on{color:var(--fg);border-bottom-color:var(--accent)}
.s-hcl .tabs .on,.s-hcd .tabs .on{font-weight:700;border-bottom-width:3px}
.tabs .d{color:var(--disabled-fg)}
.chk{display:inline-flex;align-items:center;gap:6px}
.box{width:16px;height:16px;border:1px solid var(--border-strong);border-radius:4px;background:var(--surface);display:inline-flex;align-items:center;justify-content:center;font-size:12px;line-height:1}
.box.on{background:var(--accent);border-color:var(--accent);color:var(--accent-fg)}
.radio{border-radius:50%}
.radio.on::after{content:"";width:6px;height:6px;border-radius:50%;background:var(--accent-fg)}
.sw{width:34px;height:20px;border-radius:10px;background:var(--border-strong);position:relative;display:inline-block}
.sw::after{content:"";position:absolute;top:2px;left:2px;width:16px;height:16px;border-radius:50%;background:var(--knob)}
.sw.on{background:var(--accent)}.sw.on::after{left:16px}
.scroll{width:160px;height:12px;background:var(--track);border-radius:6px;position:relative}
.scroll i{position:absolute;left:20px;width:60px;top:2px;height:8px;border-radius:4px;background:var(--thumb)}
.scroll.h i{background:var(--thumb-hover)}
.slider{width:160px;height:4px;background:var(--border-strong);border-radius:2px;position:relative}
.slider b{position:absolute;left:0;width:70px;height:4px;background:var(--accent);border-radius:2px}
.slider i{position:absolute;left:62px;top:-6px;width:16px;height:16px;border-radius:50%;background:var(--knob);border:1px solid var(--border-strong)}
.tip{background:var(--tooltip-bg);color:var(--tooltip-fg);padding:4px 8px;border-radius:6px}
.chip{padding:2px 8px;border-radius:10px;font-size:12px}
.ok{background:var(--success);color:var(--success-fg)}.warn{background:var(--warning);color:var(--warning-fg)}.bad{background:var(--danger);color:var(--danger-fg)}
.chrome{background:var(--chrome);padding:6px 10px;border-radius:6px 6px 0 0;display:flex;justify-content:space-between}
.card{background:var(--raised);border:1px solid var(--border);border-radius:6px}
.sw-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(112px,1fr));gap:6px;margin-top:12px}
.sw-grid div{border:1px solid var(--border);border-radius:6px;overflow:hidden;font-size:11px}
.sw-grid b{display:block;height:28px}
.sw-grid span{display:block;padding:3px 5px;color:var(--fg);background:var(--raised)}
table.acc{border-collapse:collapse;width:100%}
table.acc td,table.acc th{padding:6px;text-align:left;vertical-align:middle}
section.accents{padding:16px 20px;background:#ddd}
'''
def panel(n, swatches=True):
    t = ALLSETS[n]
    sw = '' if not swatches else ''.join('<div><b style="background:%s"></b><span>%s<br>%s</span></div>' % (t[k], k, t[k] if t[k].startswith('#') else 'alpha') for k in ORDER)
    return '''<section class="panel %s"><h2>%s</h2>
<div class="card"><div class="chrome"><span>Window title</span><span style="color:var(--muted)">chrome</span></div><div style="padding:10px 12px">
<div class="row"><span class="lbl">Buttons: normal, hover, pressed, accent, accent hover, accent pressed, focused, disabled</span>
<button class="btn">Cancel</button><button class="btn hov">Hover</button><button class="btn prs">Pressed</button>
<button class="btn acc">Save</button><button class="btn acc hov">Hover</button><button class="btn acc prs">Pressed</button>
<button class="btn acc focus">Focused</button><button class="btn focus">Focused</button><button class="btn dis">Disabled</button></div>
<div class="row"><span class="lbl">Entry, focused entry, selection, muted text</span>
<span class="entry"><span class="ph">Search</span></span>
<span class="entry focus">Name: <span class="sel">selected text</span></span>
<span style="color:var(--muted)">Muted help text</span></div>
<div class="row"><span class="lbl">Segmented control, tabs</span>
<span class="seg"><span>Day</span><span class="on">Week</span><span>Month</span></span>
<div class="tabs"><span class="on">General</span><span>Colors</span><span class="d">Advanced</span></div></div>
<div class="row"><span class="lbl">Check box, radio, switch, slider, scroll bar (thumb, hover)</span>
<span class="chk"><span class="box on">&#10003;</span>On</span><span class="chk"><span class="box"></span>Off</span>
<span class="chk"><span class="box radio on"></span>One</span><span class="chk"><span class="box radio"></span>Two</span>
<span class="sw on"></span><span class="sw"></span>
<span class="slider"><b></b><i></i></span>
<span class="scroll"><i></i></span><span class="scroll h"><i></i></span></div>
<div class="row" style="align-items:flex-start"><span class="lbl">Menu (hover row, disabled row), tooltip, status</span>
<div class="menu"><div>Open<span class="k">Ctrl+O</span></div><div class="mh">Save<span class="k">Ctrl+S</span></div><div class="d">Revert</div><hr><div>Quit</div></div>
<span class="tip">A tooltip</span>
<span class="chip ok">Saved</span><span class="chip warn">! Low space</span><span class="chip bad">&#215; Failed</span></div>
</div></div>
%s</section>''' % (CL[n], TITLE[n], sw and '<div class="sw-grid">%s</div>' % sw)

def accent_rows():
    rows = ['<tr><th>Input</th>' + ''.join('<th>%s</th>' % TITLE[n] for n in NAMES) + '</tr>']
    for nm, x in J['named'].items():
        cells = []
        for n in NAMES:
            d = NO[nm][n]; t = S[n]
            sty = ('--accent:%s;--accent-hover:%s;--accent-pressed:%s;--accent-fg:%s;--focus-ring:%s;--selection-bg:%s;--selection-fg:%s'
                   % (d['accent'], d['accent-hover'], d['accent-pressed'], d['accent-fg'], d['focus-ring'], d['selection-bg'], d['selection-fg']))
            cells.append('<td class="panel %s" style="%s"><button class="btn acc focus">OK</button> <button class="btn acc hov">Hover</button> <span class="sel">select</span> <span class="box on">&#10003;</span></td>' % (CL[n], sty))
        rows.append('<tr><td><b style="display:inline-block;width:14px;height:14px;background:%s;vertical-align:middle"></b> %s <code>%s</code></td>%s</tr>' % (x, nm, x, ''.join(cells)))
    return '\n'.join(rows)

page = '''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>Modern palette: preview</title>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>%s</style></head><body>
<header><h1>Modern palette: preview</h1>
<div>Before: today's values (ztk <code>modern.css</code> at origin/main, the Tk theme of <code>wl-render-theme</code>). After: our palette, neutral hue 85, accent hue 222, OKLCH, with the same controls in the same order. The values come from <code>gen.py</code>; see <code>palette.md</code>.</div></header>
<h2 class="part">Before</h2>
<div class="grid">%s</div>
<h2 class="part">After</h2>
<div class="grid">%s</div>
<section class="accents"><h2 style="margin:0 0 8px;font-size:15px">System accents: the accent rule on 9 test accents</h2>
<table class="acc">%s</table></section>
</body></html>
''' % (style, ''.join(panel(n) for n in BEFORE), ''.join(panel(n) for n in NAMES), accent_rows())
os.makedirs(os.path.join(D, 'shots'), exist_ok=True)
for n in ALLSETS:
    one = ('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>%s</title><style>%s\nbody{background:%s}</style></head><body>%s</body></html>'
           % (TITLE[n], style, ALLSETS[n]['bg'], panel(n, False)))
    open(os.path.join(D, 'shots', n + '.html'), 'w').write(one)
open(os.path.join(D, 'palette.html'), 'w').write(page)
print('wrote palette.md palette.css palette.tcl palette.html')
