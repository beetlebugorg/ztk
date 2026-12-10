#!/usr/bin/env python3
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
"""Makes the first picture of the README and of the site home page.

The picture shows one game of the Toys page, run by the same script
(docs/toys/native/GAME.tcl), on three devices of different sizes: a
desktop window, a tablet, and a phone, with their bottoms on one line.
Each game is on its title screen with "Endless street" selected, the
state of the phone pictures.

- The phone is the file PHONE in docs/site/shots, from the iOS
  Simulator (docs/dev/platform-shots.md).
- The tablet is the file TABLET, from the iPad Simulator in landscape.
  With no such file, the picture has only the window and the phone.
- The desktop window is the first file of DESKTOPS that exists: a real
  window of macOS or Windows with its frame and its shadow. With none,
  this script runs zig-out/bin/ztk --headless at scale 2 on the game,
  and puts the render inside a window frame that it draws.

The script draws only the background, the window frame of a headless
render, the device frames, and the shadows. Each pixel inside a window or
a screen comes from a screenshot or a render of ztk. The game draws its
own colors, so only the background and the frames follow the scheme.

It also makes the pictures of the row "On the desktop" under it, from
the headless renders of tools/pictures.py in the same drawn window frame:
desk-spreadsheet-SCHEME.png with the spreadsheet, and
desk-vector-dashboard-SCHEME.png with the vector tool and the status
board side by side.

Use: python3 -I tools/hero.py   (needs Pillow, and zig build first)
It writes docs/site/shots/hero-*.png and desk-*.png in light and dark at
scale 2.
"""
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / "docs" / "site" / "shots"
FONT = ROOT / "assets" / "fonts" / "Inter-Regular.ttf"
ZTK = ROOT / "zig-out" / "bin" / "ztk"

GAME = "lamplighter"
TITLE = "Lamplighter"     # the title of the window that this script draws
# The keys that select "Endless street" on the title screen, as the phones show it.
KEYS = ["right", "right"]

W = 1660                  # device pixels; the page shows it at 830 wide
MARGIN = 56
TITLE_H = 44              # the title bar of the drawn window frame
SPACE = 48                # the space between two devices
TABLET_H = 0.62           # the height of the tablet frame, relative to the window
PHONE_H = 0.34            # the height of the phone frame, relative to the window

DESKTOPS = [f"macos-toy-{GAME}", f"windows-toy-{GAME}"]
TABLET = f"ios-ipad-toy-{GAME}"
PHONE = f"ios-toy-{GAME}"

SCHEMES = {
    "light": {
        "bg_top": (238, 241, 246), "bg_bottom": (223, 229, 237),
        "title_bg": (246, 247, 249), "title_fg": (60, 66, 75), "line": (208, 213, 221),
        "bezel": (32, 35, 40), "shadow": (20, 30, 45, 70),
    },
    "dark": {
        "bg_top": (24, 29, 37), "bg_bottom": (14, 17, 22),
        "title_bg": (38, 41, 46), "title_fg": (200, 204, 210), "line": (60, 64, 72),
        "bezel": (70, 74, 82), "shadow": (0, 0, 0, 140),
    },
}


def shot(name, scheme):
    """Gives NAME-SCHEME.png, or NAME.png for a picture with one look, or
    None. A picture is a stored file or a picture that tools/pictures.py
    makes."""
    for path in (SHOTS / f"{name}-{scheme}.png", SHOTS / f"{name}.png", MADE / f"{name}-{scheme}.png", MADE / f"{name}.png"):
        if path.is_file():
            return Image.open(path).convert("RGBA")
    return None


def render():
    """Renders the game on the headless backend at scale 2, after KEYS."""
    script = [f"source {{{ROOT / 'docs' / 'toys' / 'native' / (GAME + '.tcl')}}}"]
    t = 800
    for key in KEYS:
        script.append(f"after {t} {{toy_input {key} press}}")
        script.append(f"after {t + 100} {{toy_input {key} release}}")
        t += 300
    with tempfile.TemporaryDirectory() as tmp:
        src, out = Path(tmp) / "hero.tcl", Path(tmp) / "hero.png"
        src.write_text("\n".join(script) + "\n", encoding="utf-8")
        # The game saves to toy.save in the current folder: keep it in tmp.
        subprocess.run([str(ZTK), "--headless", "--scale", "2", "--exit-after-frames", "200",
                        "--screenshot", str(out), str(src)], cwd=tmp, check=True,
                       env={"ZTK_NO_ANIMATION": "1"}, capture_output=True)
        return Image.open(out).convert("RGBA")


def rounded_mask(size, radius):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), radius, fill=255)
    return mask


def shadow(canvas, box, radius, color):
    """Draws a soft shadow under the box, a little lower than the box."""
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    x0, y0, x1, y1 = box
    ImageDraw.Draw(layer).rounded_rectangle((x0 + 4, y0 + 18, x1 - 4, y1 + 18), radius, fill=color)
    canvas.alpha_composite(layer.filter(ImageFilter.GaussianBlur(26)))


def background(c, w, h):
    grad = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / (h - 1)
        grad.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(c["bg_top"], c["bg_bottom"])))
    return grad.resize((w, h)).convert("RGBA")


# The pictures of the row "On the desktop": each is a list of
# (shot name, window title), side by side at one height.
DESK = {
    "desk-spreadsheet": [("spreadsheet", "Spreadsheet")],
    "desk-vector-dashboard": [("vector", "Vector"), ("dashboard", "Print farm")],
}
DESK_H = 680              # the height of the shots in a picture of two windows


def window(img, title, c, w):
    """Gives the shot at the width w in the drawn window frame, with its title."""
    h = round(img.height * w / img.width) + TITLE_H
    win = Image.new("RGBA", (w, h), c["title_bg"] + (255,))
    win.paste(img.convert("RGB").resize((w, h - TITLE_H), Image.LANCZOS), (0, TITLE_H))
    d = ImageDraw.Draw(win)
    d.line((0, TITLE_H - 1, w, TITLE_H - 1), fill=c["line"], width=2)
    font = ImageFont.truetype(str(FONT), 22)
    d.text((w // 2, TITLE_H // 2), title, font=font, fill=c["title_fg"], anchor="mm")
    win.putalpha(rounded_mask(win.size, 14))
    ImageDraw.Draw(win).rounded_rectangle((0, 0, w - 1, h - 1), 14, outline=c["line"], width=2)
    return win


def make_desk(name, scheme):
    c = SCHEMES[scheme]
    shots = [(shot(n, scheme), t) for n, t in DESK[name]]
    if len(shots) == 1:
        # One window at the size of its shot.
        wins = [window(shots[0][0], shots[0][1], c, shots[0][0].width)]
    else:
        wins = [window(img, t, c, round(img.width * DESK_H / img.height)) for img, t in shots]
    w = sum(x.width for x in wins) + SPACE * (len(wins) - 1) + 2 * MARGIN
    h = max(x.height for x in wins) + 2 * MARGIN
    canvas = background(c, w, h)
    x = MARGIN
    for win in wins:
        y = (h - win.height) // 2
        shadow(canvas, (x, y, x + win.width, y + win.height), 14, c["shadow"])
        canvas.alpha_composite(win, (x, y))
        x += win.width + SPACE
    canvas.putalpha(rounded_mask(canvas.size, 28))
    out = SHOTS / f"{name}-{scheme}.png"
    canvas.save(out, optimize=True)
    print(f"wrote {out.relative_to(ROOT)} {w}x{h} ({out.stat().st_size // 1024} KB)")


def device(img, h, bezel, radius, c):
    """Gives the screenshot img at the height h in a device frame."""
    sh = h - 2 * bezel
    sw = round(img.width * sh / img.height)
    frame = Image.new("RGBA", (sw + 2 * bezel, h), c["bezel"] + (255,))
    screen = img.convert("RGB").resize((sw, sh), Image.LANCZOS)
    frame.paste(screen, (bezel, bezel), rounded_mask(screen.size, max(radius - bezel, 4)))
    frame.putalpha(rounded_mask(frame.size, radius))
    return frame


def make(scheme, headless):
    c = SCHEMES[scheme]

    # The desktop window: a real window, or the headless render in a drawn frame.
    desk = next((img for img in (shot(n, scheme) for n in DESKTOPS) if img), None)
    if desk is not None:
        # A real window has the shadow of the system around it. Keep only
        # the window, with its round corners, and draw one shadow here.
        desk = desk.crop(desk.getchannel("A").point(lambda a: 255 if a > 250 else 0).getbbox())
    else:
        desk = window(headless, TITLE, c, headless.width)

    # Each device at a height relative to the window, so the sizes differ:
    # the window is the largest, the tablet is in the middle, the phone is small.
    ref = 1000
    items = [(desk.resize((round(desk.width * ref / desk.height), ref), Image.LANCZOS), 14)]
    tablet = shot(TABLET, scheme)
    if tablet is not None:
        items.append((device(tablet, round(ref * TABLET_H), 28, 52, c), 52))
    items.append((device(shot(PHONE, scheme), round(ref * PHONE_H), 24, 64, c), 64))

    # Scale all to fit the width, with the bottoms on one line.
    f = (W - 2 * MARGIN - SPACE * (len(items) - 1)) / sum(img.width for img, _ in items)
    items = [(img.resize((round(img.width * f), round(img.height * f)), Image.LANCZOS), round(r * f)) for img, r in items]
    h = max(img.height for img, _ in items) + 2 * MARGIN
    canvas = background(c, W, h)
    x, base = MARGIN, h - MARGIN
    for img, radius in items:
        y = base - img.height
        shadow(canvas, (x, y, x + img.width, y + img.height), radius, c["shadow"])
        canvas.alpha_composite(img, (x, y))
        x += img.width + SPACE

    out = SHOTS / f"hero-{scheme}.png"
    # Round the corners of the background, so the picture needs no border on a page.
    canvas.putalpha(rounded_mask(canvas.size, 28))
    canvas.save(out, optimize=True)
    print(f"wrote {out.relative_to(ROOT)} {W}x{h} ({out.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(ROOT / "tools"))
    import pictures

    MADE = ROOT / "zig-out" / "pictures"
    pictures.make(MADE)
    real = any(shot(n, s) for n in DESKTOPS for s in SCHEMES)
    frame = None if real else render()
    for s in SCHEMES:
        make(s, frame)
    # The pictures of the row "On the desktop" come from tools/desk-shots.tcl.
