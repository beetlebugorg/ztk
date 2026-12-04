# SPDX-License-Identifier: BSD-2-Clause
"""Generate the ztk/Tk palette from its OKLCH definition, check it, and
write palette.md, palette.css, palette.tcl, palette.html, and check.json.
Run: python3 -I gen.py OUTDIR"""
import math, random, sys, os, json
from functools import lru_cache

OUT = sys.argv[1] if len(sys.argv) > 1 else '.'

# ---------- color math (OKLab, from its published matrices) ----------
def lin2s(x):
    return 12.92 * x if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055

def s2lin(x):
    return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4

def oklab2lin(L, a, b):
    l_ = L + 0.3963377774 * a + 0.2158037573 * b
    m_ = L - 0.1055613458 * a - 0.0638541728 * b
    s_ = L - 0.0894841775 * a - 1.2914855480 * b
    l, m, s = l_ ** 3, m_ ** 3, s_ ** 3
    return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)

def lin2oklab(r, g, b):
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l_, m_, s_ = [math.copysign(abs(v) ** (1 / 3), v) for v in (l, m, s)]
    return (0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
            1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
            0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_)

def lch2lin(L, C, h):
    hr = math.radians(h)
    return oklab2lin(L, C * math.cos(hr), C * math.sin(hr))

def ingamut(rgb):
    return all(-1e-6 <= v <= 1 + 1e-6 for v in rgb)

@lru_cache(maxsize=None)
def oklch(L, C, h):
    """OKLCH to hex. Out of gamut: keep L and h, cut C by bisection."""
    rgb = lch2lin(L, C, h)
    if not ingamut(rgb):
        lo, hi = 0.0, C
        for _ in range(24):
            mid = (lo + hi) / 2
            if ingamut(lch2lin(L, mid, h)):
                lo = mid
            else:
                hi = mid
        rgb = lch2lin(L, lo, h)
    return '#' + ''.join('%02x' % int(min(1.0, max(0.0, lin2s(min(1.0, max(0.0, v))))) * 255 + 0.5) for v in rgb)

def hex2rgb(x):
    return tuple(int(x[i:i + 2], 16) / 255 for i in (1, 3, 5))

@lru_cache(maxsize=None)
def hex2lch(x):
    L, a, b = lin2oklab(*[s2lin(v) for v in hex2rgb(x)])
    C = math.hypot(a, b)
    h = math.degrees(math.atan2(b, a)) % 360
    return L, C, h

def hex2lab(x):
    return lin2oklab(*[s2lin(v) for v in hex2rgb(x)])

@lru_cache(maxsize=None)
def lum(x):
    r, g, b = [s2lin(v) for v in hex2rgb(x)]
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

def cr(a, b):
    la, lb = lum(a), lum(b)
    if la < lb:
        la, lb = lb, la
    return (la + 0.05) / (lb + 0.05)

def apca(txt, bg):
    """APCA-W3 0.0.98G-4g contrast, Lc. Sign: + dark on light."""
    def ys(x):
        r, g, b = hex2rgb(x)
        y = 0.2126729 * r ** 2.4 + 0.7151522 * g ** 2.4 + 0.0721750 * b ** 2.4
        return y + (0.022 - y) ** 1.414 if y < 0.022 else y
    yt, yb = ys(txt), ys(bg)
    if abs(yb - yt) < 0.0005:
        return 0.0
    if yb > yt:
        s = (yb ** 0.56 - yt ** 0.57) * 1.14
        o = 0 if s < 0.1 else s - 0.027
    else:
        s = (yb ** 0.65 - yt ** 0.62) * 1.14
        o = 0 if s > -0.1 else s + 0.027
    return o * 100

def rgba(x, a):
    r, g, b = [int(round(v * 255)) for v in hex2rgb(x)]
    return 'rgba(%d, %d, %d, %.2f)' % (r, g, b, a)

# ---------- the definition ----------
H_N = 85.0      # neutral hue: warm stone
H_A = 222.0     # accent hue: steel blue-green
H_OK, H_WARN, H_BAD = 150.0, 70.0, 27.0
C_A = 0.075     # accent chroma: muted
C_STATUS = 0.10

def cn(L):      # neutral chroma: 0.0045 at the ends, 0.0095 at L 0.5
    return 0.0045 + 0.005 * 4 * L * (1 - L)

def N(L):
    return oklch(L, cn(L), H_N)

def seek(make, L0, step, ok, lim=(0.05, 0.995)):
    L = L0
    while lim[0] <= L <= lim[1]:
        c = make(L)
        if ok(c):
            return c, L
        L = round(L + step, 4)
    raise SystemExit('seek failed from %s' % L0)

# ---------- accent rule (same code as the Tcl proc) ----------
GRID = [round(0.20 + i * 0.0025, 4) for i in range(313)]   # 0.20 .. 0.98
OFFS = {'light': (-0.035, -0.07), 'dark': (0.02, 0.04),
        'hc-light': (-0.035, -0.07), 'hc-dark': (-0.03, -0.055)}
GAP = {'light': True, 'dark': False, 'hc-light': True, 'hc-dark': True}

def derive(user, base, scheme, hc=False):
    """From a user accent (hex) and the neutral base of one scheme, give
    the accent tokens. Keep the user hue and chroma; move only L."""
    Lu, Cu, h = hex2lch(user)
    dH, dP = OFFS[scheme]
    dark = scheme.endswith('dark')
    fgmin = 7.0 if hc else 4.5
    whites = [base['white'], base['ink']]
    i0 = min(range(len(GRID)), key=lambda i: (abs(GRID[i] - Lu), i))
    order = [i0]
    for d in range(1, len(GRID)):
        if i0 - d >= 0: order.append(i0 - d)
        if i0 + d < len(GRID): order.append(i0 + d)
    for i in order:
        L = GRID[i]
        a, ah, ap = oklch(L, Cu, h), oklch(L + dH, Cu, h), oklch(L + dP, Cu, h)
        if min(cr(a, base['bg']), cr(a, base['surface']), cr(ah, base['bg']), cr(ap, base['bg'])) < 3:
            continue
        for fg in whites:
            if min(cr(fg, a), cr(fg, ah), cr(fg, ap)) < fgmin:
                continue
            ring = find_ring(L, Cu, h, a, ah, base, dark, hc, i, GAP[scheme])
            if ring is None:
                continue
            if hc:
                sel, sfg = a, fg
            else:
                sel = selection(Cu, h, base, dark)
                sfg = base['fg']
            return {'accent': a, 'accent-hover': ah, 'accent-pressed': ap,
                    'accent-fg': fg, 'focus-ring': ring,
                    'selection-bg': sel, 'selection-fg': sfg, 'L': L}
    return None

def find_ring(L, Cu, h, a, ah, base, dark, hc, i0, gap):
    vs = [base['bg'], base['surface'], base['raised']]
    if not gap:         # no gap: the ring touches the control
        vs += [a, ah]
    if gap and not hc:  # gap: the lightest ring that passes
        seq = list(range(len(GRID) - 1, -1, -1))
    else:
        seq = []
    for d in range(1, len(GRID) if not (gap and not hc) else 0):
        first, second = (i0 + d, i0 - d) if dark else (i0 - d, i0 + d)
        for j in (first, second):
            if 0 <= j < len(GRID): seq.append(j)
    for j in seq:
        r = oklch(GRID[j], Cu, h)
        if all(cr(r, v) >= (7.0 if hc else 3.0) for v in vs) and (not hc or cr(r, a) >= 1.5):
            return r
    return None

def selection(Cu, h, base, dark):
    Cs = min(Cu, 0.05)
    L = 0.34 if dark else 0.88
    while 0.05 < L < 0.99:
        s = oklch(L, Cs, h)
        if cr(base['fg'], s) >= 7:
            return s
        L = round(L + (0.0025 if dark else -0.0025), 4)
    return None

# ---------- base sets ----------
def text_surfaces(t):
    return [t['bg'], t['surface'], t['raised'], t['hover'], t['chrome'], t['menu-hover']]

def build(scheme, hc=False):
    dark = scheme == 'dark'
    t = {}
    if not dark:
        S = dict(raised=.996, surface=.990, bg=.962, chrome=.930, hover=.932, pressed=.905,
                 track=.940, dbg=.945, mh=.930) if not hc else \
            dict(raised=.998, surface=.998, bg=.990, chrome=.990, hover=.950, pressed=.930,
                 track=.990, dbg=.990, mh=.950)
    else:
        S = dict(raised=.265, surface=.240, bg=.210, chrome=.185, hover=.300, pressed=.330,
                 track=.255, dbg=.250, mh=.320) if not hc else \
            dict(raised=.160, surface=.150, bg=.140, chrome=.140, hover=.260, pressed=.300,
                 track=.140, dbg=.140, mh=.260)
    for k, kk in [('raised', 'raised'), ('surface', 'surface'), ('bg', 'bg'), ('chrome', 'chrome'),
                  ('hover', 'hover'), ('pressed', 'pressed'), ('track', 'track'),
                  ('disabled-bg', 'dbg'), ('menu-hover', 'mh')]:
        t[k] = N(S[kk])
    t['menu-bg'] = t['raised']
    surf = text_surfaces(t)
    up = 0.0025 if dark else -0.0025
    # body text
    t['fg'] = N(.130 if hc else .235) if not dark else N(.985 if hc else .940)
    mt = 7.0 if hc else 4.5
    t['muted'], _ = seek(N, .55 if dark else .70, up,
                         lambda c: all(cr(c, s) >= mt for s in surf) and
                         all(abs(apca(c, s)) >= (75 if hc else 60) for s in surf))
    bt = 4.5 if hc else 1.5
    t['border'], _ = seek(N, .25 if dark else .93, up,
                          lambda c: all(cr(c, s) >= bt for s in t_list(t, 'bg', 'surface', 'raised')))
    st = 4.5 if hc else 3.0
    t['border-strong'], _ = seek(N, .30 if dark else .90, up,
                                 lambda c: all(cr(c, s) >= st for s in t_list(t, 'bg', 'surface', 'raised', 'hover', 'track')) and
                                 ((dark and not hc) or abs(apca(c, t['bg'])) >= 45))
    t['thumb'], Lt = seek(N, .30 if dark else .90, up,
                          lambda c: all(cr(c, s) >= st for s in t_list(t, 'bg', 'surface', 'track')) and (not hc or abs(apca(c, t['track'])) >= 45))
    t['thumb-hover'] = N(Lt + (0.10 if dark else -0.10))
    t['disabled-fg'] = N(.47 if dark else .66) if not hc else \
        seek(N, .55 if dark else .70, up, lambda c: all(cr(c, s) >= 4.5 for s in surf))[0]
    t['knob'] = N(.950 if dark else .997) if not (hc and dark) else N(.130)
    t['tooltip-bg'] = N(.900 if dark else .300) if not hc else N(.985 if dark else .130)
    t['tooltip-fg'] = N(.235 if dark else .975) if not hc else N(.130 if dark else .990)
    t['white'], t['ink'] = N(.995), N(.180)
    # status fills: light uses white text, dark uses ink text
    for name, hh in (('success', H_OK), ('warning', H_WARN), ('danger', H_BAD)):
        fgc = t['ink'] if dark else t['white']
        need = 7.0 if hc else 4.5
        c, _ = seek(lambda L: oklch(L, C_STATUS, hh), .55 if dark else .70, up,
                    lambda c: cr(fgc, c) >= need and abs(apca(fgc, c)) >= (75 if hc else 60) and cr(c, t['bg']) >= 3 and cr(c, t['surface']) >= 3)
        t[name], t[name + '-fg'] = c, fgc
    # accent: the default is the accent rule on our seed
    seed = oklch(.55, C_A, H_A)
    acc = derive(seed, t, ('hc-' if hc else '') + scheme, hc)
    assert acc, scheme
    acc.pop('L')
    t.update(acc)
    sh = N(.15)
    t['shadow'] = rgba(sh, .45 if dark else .20)
    t['scrim'] = rgba(sh, .55 if dark else .32)
    t['accent-soft'] = rgba(t['accent'], .28 if dark else .18)
    t['chrome-hover'] = t['hover']
    return t

def t_list(t, *ks):
    return [t[k] for k in ks]

SETS = {'light': build('light'), 'dark': build('dark'),
        'hc-light': build('light', True), 'hc-dark': build('dark', True)}

TOKENS = ['bg', 'surface', 'raised', 'chrome', 'hover', 'pressed', 'track', 'fg', 'muted',
          'border', 'border-strong', 'accent', 'accent-hover', 'accent-pressed', 'accent-fg',
          'accent-soft', 'focus-ring', 'selection-bg', 'selection-fg', 'disabled-fg', 'disabled-bg',
          'menu-bg', 'menu-hover', 'tooltip-bg', 'tooltip-fg', 'thumb', 'thumb-hover', 'knob',
          'success', 'success-fg', 'warning', 'warning-fg', 'danger', 'danger-fg', 'shadow', 'scrim']

# ---------- rule checks ----------
def checks(name, t):
    hc = name.startswith('hc')
    dark = name.endswith('dark')
    R = []
    def add(rule, what, a, b, wmin, amin, note=''):
        w, l = cr(a, b), apca(a, b)
        R.append(dict(set=name, rule=rule, pair=what, a=a, b=b, wcag=round(w, 2), apca=round(l, 1),
                      wmin=wmin, amin=amin, wpass=w >= wmin, apass=(amin is None or abs(l) >= amin), note=note))
    body = 7.0
    for s in ['bg', 'surface', 'raised', 'hover', 'chrome', 'menu-hover', 'pressed']:
        add('1.4.6 AAA body', 'fg on ' + s, t['fg'], t[s], body, 75)
    for s in ['bg', 'surface', 'raised', 'hover', 'chrome', 'menu-hover']:
        add('1.4.6 AAA' if hc else '1.4.3 AA', 'muted on ' + s, t['muted'], t[s], 7.0 if hc else 4.5, 60)
    fm = 7.0 if hc else 4.5
    for s in ['accent', 'accent-hover', 'accent-pressed']:
        add('1.4.6 AAA' if hc else '1.4.3 AA', 'accent-fg on ' + s, t['accent-fg'], t[s], fm, 60)
    add('1.4.6 AAA' if hc else '1.4.3 AA', 'selection-fg on selection-bg', t['selection-fg'], t['selection-bg'], fm, 60)
    add('1.4.6 AAA', 'tooltip-fg on tooltip-bg', t['tooltip-fg'], t['tooltip-bg'], 7.0, 75)
    for s in ['success', 'warning', 'danger']:
        add('1.4.6 AAA' if hc else '1.4.3 AA', s + '-fg on ' + s, t[s + '-fg'], t[s], fm, 60)
    um = 4.5 if hc else 3.0
    for s in ['bg', 'surface', 'raised', 'hover', 'track']:
        add('1.4.11 non-text', 'border-strong (entry, check, radio, slider track) vs ' + s,
            t['border-strong'], t[s], um, 45)
    for s in ['bg', 'surface', 'raised']:
        add('plain border', 'border (separator) vs ' + s, t['border'], t[s], 4.5 if hc else 1.5, None,
            'decorative' if not hc else '')
    for s in ['bg', 'surface']:
        add('1.4.11 non-text', 'accent (tab marker, segmented, checked box) vs ' + s, t['accent'], t[s], 3.0, 45)
    for s in ['accent-hover', 'accent-pressed']:
        add('1.4.11 non-text', s + ' vs bg', t[s], t['bg'], 3.0, 45)
    for s in ['track', 'bg', 'surface']:
        add('1.4.11 non-text', 'thumb vs ' + s, t['thumb'], t[s], um, 45)
        add('1.4.11 non-text', 'thumb-hover vs ' + s, t['thumb-hover'], t[s], um, 45)
    add('1.4.11 non-text', 'knob vs accent (switch on)', t['knob'], t['accent'], 3.0, 45)
    add('1.4.11 non-text', 'knob vs border-strong (switch off)', t['knob'], t['border-strong'], 3.0, 45)
    for s in ['success', 'warning', 'danger']:
        add('1.4.11 non-text', s + ' vs bg', t[s], t['bg'], 3.0, 45)
    rs = ['bg', 'surface', 'raised'] + ([] if GAP[name] else ['accent', 'accent-hover'])
    for s in rs:
        add('2.4.13 focus', 'focus-ring vs ' + s, t['focus-ring'], t[s], 7.0 if hc else 3.0, 45)
    if hc:
        add('2.4.13 focus', 'focus-ring vs accent (2 px gap of bg between)', t['focus-ring'], t['accent'], 1.5, None, 'not adjacent; kept apart')
    elif GAP[name]:
        add('2.4.13 focus', 'focus-ring vs accent (2 px gap of bg between)', t['focus-ring'], t['accent'], 0, None, 'not adjacent; no rule')
    for s in ['bg', 'disabled-bg']:
        add('exempt' if not hc else '1.4.3 AA', 'disabled-fg on ' + s, t['disabled-fg'], t[s], 4.5 if hc else 0, None,
            'disabled: exempt from 1.4.3' if not hc else '')
    return R

ALL = []
for n, t in SETS.items():
    ALL += checks(n, t)

# ---------- named and random accents ----------
NAMED = {  # our own test accents: OKLCH L 0.60, C 0.12, one hue each
    'red': oklch(.60, .12, 25), 'orange': oklch(.60, .12, 55), 'yellow': oklch(.60, .12, 95),
    'green': oklch(.60, .12, 145), 'teal': oklch(.60, .12, 190), 'blue': oklch(.60, .12, 250),
    'purple': oklch(.60, .12, 305), 'pink': oklch(.60, .12, 350), 'slate': oklch(.60, .03, 250)}

def accent_ok(d, base, hc, gap):
    fm = 7.0 if hc else 4.5
    errs = []
    if d is None:
        return ['no L passes']
    for s in ['accent', 'accent-hover', 'accent-pressed']:
        if cr(d['accent-fg'], d[s]) < fm: errs.append('fg/' + s)
    for s in ['bg', 'surface', 'raised'] + ([] if gap else ['accent', 'accent-hover']):
        v = base[s] if s in base and not s.startswith('accent') else d[s]
        if cr(d['focus-ring'], v) < (7.0 if hc else 3): errs.append('ring/' + s)
    if hc and cr(d['focus-ring'], d['accent']) < 1.5: errs.append('ring/accent')
    if cr(d['selection-fg'], d['selection-bg']) < 4.5: errs.append('sel')
    if cr(d['accent'], base['bg']) < 3: errs.append('accent/bg')
    return errs

rng = random.Random(20261204)
RAND = ['#%06x' % rng.randrange(0, 1 << 24) for _ in range(500)]
acc_res = {}
fails = 0
for n, base in SETS.items():
    hc = n.startswith('hc')
    f = 0
    for x in RAND + list(NAMED.values()):
        d = derive(x, base, n, hc)
        e = accent_ok(d, base, hc, GAP[n])
        if e:
            f += 1
            print('FAIL', n, x, e)
        elif d is not None:
            Lu, Cu, _ = hex2lch(x)
    acc_res[n] = f
    fails += f
RAND_OUT = {x: {s: derive(x, SETS[s], s, s.startswith('hc')) for s in SETS} for x in RAND[:40]}
NAMED_OUT = {n: {s: derive(x, SETS[s], s, s.startswith('hc')) for s in SETS} for n, x in NAMED.items()}

# ---------- sources: values that must not appear ----------
SRC = {}
def src(name, vals):
    for v in vals.split():
        SRC.setdefault('#' + v.lower(), name)
src('ztk/Tk current', 'f5f5f7 1d1d1f 6e6e73 2563eb f59e0b ef4444 ffffff c7c7cc 7aa2f7 1d4ed8 e8e8ea 1e1e1e f2f2f2 a0a0a5 4c8dff fbbf24 f87171 0b1220 48484a 2a2a2c 6aa0ff 2c2c2e 98989a 6e6e6f e9e9eb ebebed 787878 a5a5a5 2e2e2e 333335 999999')
src('Apple', '007aff 0a84ff 34c759 30d158 ff3b30 ff453a ff9500 ff9f0a ffcc00 ffd60a 5856d6 5e5ce6 af52de bf5af2 ff2d55 ff375f 5ac8fa 64d2ff 8e8e93 aeaeb2 c7c7cc d1d1d6 e5e5ea f2f2f7 636366 48484a 3a3a3c 2c2c2e 1c1c1e f5f5f7 1d1d1f 6e6e73 86868b d2d2d7 e8e8ed 000000 ffffff 0071e3 0066cc 2997ff')
TW = '''f8fafc f1f5f9 e2e8f0 cbd5e1 94a3b8 64748b 475569 334155 1e293b 0f172a 020617
f9fafb f3f4f6 e5e7eb d1d5db 9ca3af 6b7280 4b5563 374151 1f2937 111827 030712
fafafa f4f4f5 e4e4e7 d4d4d8 a1a1aa 71717a 52525b 3f3f46 27272a 18181b 09090b
fafafa f5f5f5 e5e5e5 d4d4d4 a3a3a3 737373 525252 404040 262626 171717 0a0a0a
fafaf9 f5f5f4 e7e5e4 d6d3d1 a8a29e 78716c 57534e 44403c 292524 1c1917 0c0a09
fef2f2 fee2e2 fecaca fca5a5 f87171 ef4444 dc2626 b91c1c 991b1b 7f1d1d 450a0a
fff7ed ffedd5 fed7aa fdba74 fb923c f97316 ea580c c2410c 9a3412 7c2d12 431407
fffbeb fef3c7 fde68a fcd34d fbbf24 f59e0b d97706 b45309 92400e 78350f 451a03
fefce8 fef9c3 fef08a fde047 facc15 eab308 ca8a04 a16207 854d0e 713f12 422006
f7fee7 ecfccb d9f99d bef264 a3e635 84cc16 65a30d 4d7c0f 3f6212 365314 1a2e05
f0fdf4 dcfce7 bbf7d0 86efac 4ade80 22c55e 16a34a 15803d 166534 14532d 052e16
ecfdf5 d1fae5 a7f3d0 6ee7b7 34d399 10b981 059669 047857 065f46 064e3b 022c22
f0fdfa ccfbf1 99f6e4 5eead4 2dd4bf 14b8a6 0d9488 0f766e 115e59 134e4a 042f2e
ecfeff cffafe a5f3fc 67e8f9 22d3ee 06b6d4 0891b2 0e7490 155e75 164e63 083344
f0f9ff e0f2fe bae6fd 7dd3fc 38bdf8 0ea5e9 0284c7 0369a1 075985 0c4a6e 082f49
eff6ff dbeafe bfdbfe 93c5fd 60a5fa 3b82f6 2563eb 1d4ed8 1e40af 1e3a8a 172554
eef2ff e0e7ff c7d2fe a5b4fc 818cf8 6366f1 4f46e5 4338ca 3730a3 312e81 1e1b4b
f5f3ff ede9fe ddd6fe c4b5fd a78bfa 8b5cf6 7c3aed 6d28d9 5b21b6 4c1d95 2e1065
faf5ff f3e8ff e9d5ff d8b4fe c084fc a855f7 9333ea 7e22ce 6b21a8 581c87 3b0764
fdf4ff fae8ff f5d0fe f0abfc e879f9 d946ef c026d3 a21caf 86198f 701a75 4a044e
fdf2f8 fce7f3 fbcfe8 f9a8d4 f472b6 ec4899 db2777 be185d 9d174d 831843 500724
fff1f2 ffe4e6 fecdd3 fda4af fb7185 f43f5e e11d48 be123c 9f1239 881337 4c0519'''
src('Tailwind v3', TW)
src('GNOME/libadwaita', '3584e4 1c71d8 1a5fb4 62a0ea 99c1f1 78aeed 8ff0a4 57e389 33d17a 2ec27e 26a269 f9f06b f8e45c f6d32d f5c211 e5a50a ffbe6f ffa348 ff7800 e66100 c64600 f66151 ed333b e01b24 c01c28 a51d2d dc8add c061cb 9141ac 813d9c 613583 cdab8f b5835a 986a44 865e3c 63452c f6f5f4 deddda c0bfbc 9a9996 77767b 5e5c64 3d3846 241f31 fafafa 242424 303030 ebebeb 1e1e1e 383838 2e3436 eeeeec d3d7cf babdb6 888a85 555753 729fcf 3465a4 204a87')
src('Material', '6200ee 3700b3 03dac6 018786 b00020 6750a4 fffbfe 1c1b1f e8def8 625b71 7d5260 79747e cac4d0 49454f f44336 e91e63 9c27b0 673ab7 3f51b5 2196f3 03a9f4 00bcd4 009688 4caf50 8bc34a cddc39 ffeb3b ffc107 ff9800 ff5722 795548 9e9e9e 607d8b f5f5f5 eeeeee e0e0e0 bdbdbd 757575 616161 424242 212121 1a73e8 1967d2 d93025 188038 f9ab00 5f6368 202124 3c4043 dadce0 e8eaed f1f3f4 8ab4f8')
src('Fluent', '0078d4 106ebe 005a9e 004578 c7e0f4 deecf9 eff6fc f3f2f1 323130 edebe9 605e5c a19f9d 8a8886 c8c6c4 e1dfdd faf9f8 201f1e 3b3a39 d13438 a4262c 107c10 ffb900 c50f1f 0f6cbd 115ea3 0c3b5e 616161 242424 292929 d1d1d1 f5f5f5 479ef5')
src('Radix', 'fcfcfc f9f9f9 f0f0f0 e8e8e8 e0e0e0 d9d9d9 cecece bbbbbb 8d8d8d 838383 646464 202020 fcfcfd f9f9fb f0f0f3 e8e8ec e0e1e6 d9d9e0 cdced6 b9bbc6 8b8d98 80838d 60646c 1c2024 0090ff 0588f0 0d74ce 113264 3e63dd 3358d4 12a594 29a383 ffc53d e5484d 30a46c 6e56cf 8e4ec6 d6409f 111111 191919 222222 2a2a2a 313131 3a3a3a 484848 606060 6e6e6e 7b7b7b b4b4b4 eeeeee')
src('Bootstrap', '0d6efd 6c757d 198754 dc3545 ffc107 0dcaf0 212529 f8f9fa 6610f2 6f42c1 d63384 fd7e14 20c997 dee2e6 ced4da adb5bd 495057 343a40 e9ecef')
src('editor themes', '1e1e1e 252526 007acc d4d4d4 282c34 abb2bf 61afef 2e3440 88c0d0 eceff4 1a1b26 c0caf5 282a36 f8f8f2 bd93f9 002b36 fdf6e3 268bd2')

def dE(a, b):
    la, lb = hex2lab(a), hex2lab(b)
    return math.dist(la, lb)

ours = set()
for t in SETS.values():
    for k in TOKENS:
        if t[k].startswith('#'):
            ours.add(t[k])
exact = sorted(v for v in ours if v in SRC)
near = []
for v in sorted(ours):
    m = min(SRC, key=lambda s: dE(v, s))
    near.append((dE(v, m), v, m, SRC[m]))
near.sort()

# ---------- reports ----------
def fmt(x): return '%.2f' % x

summary = {
    'rules': len(ALL), 'wcag_fail': [r for r in ALL if not r['wpass']],
    'apca_fail': [(r['set'], r['pair'], r['apca']) for r in ALL if not r['apass']],
    'accent_failures': acc_res, 'exact_matches': exact, 'nearest': near[:8],
    'sources': len(SRC)}
LCH = {n: {k: [round(v, 4) for v in hex2lch(t[k])] for k in TOKENS if t[k].startswith('#')} for n, t in SETS.items()}
NAMED_LCH = {n: [round(v, 4) for v in hex2lch(x)] for n, x in NAMED.items()}
json.dump({'sets': SETS, 'lch': LCH, 'named_lch': NAMED_LCH, 'n_random': len(RAND), 'checks': ALL, 'summary': summary,
           'named': NAMED, 'named_out': NAMED_OUT, 'rand_out': RAND_OUT}, open(os.path.join(OUT, 'check.json'), 'w'), indent=1)
print('wcag fails', len(summary['wcag_fail']))
for r in summary['wcag_fail']: print('  ', r['set'], r['pair'], r['wcag'])
print('apca fails', len(summary['apca_fail']))
for r in summary['apca_fail']: print('  ', r)
print('accent failures', acc_res)
if fails or summary['wcag_fail'] or exact:
    sys.exit(1)
print('exact', exact, 'sources', len(SRC))
print('nearest', [(round(d, 4), v, m, s) for d, v, m, s in near[:6]])
for n, t in SETS.items():
    print(n, ' '.join('%s=%s' % (k, t[k]) for k in TOKENS if t[k].startswith('#')))
