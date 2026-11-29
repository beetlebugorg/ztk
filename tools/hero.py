#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Makes the first picture of the README and of the site home page.

The picture puts real ztk screenshots from docs/site/shots on a plain
background: examples/platform-gallery.tcl in its first state, in a
desktop window and on two phones. The desktop window is the first file
that exists of DESKTOPS: a real window of macOS or Windows with its
frame, or else the headless render of Linux, which gets a title bar from
this script. The script draws only the background, that title bar, a
frame for each phone, and the shadows. Each pixel inside a window or a
screen comes from a screenshot.

Use: python3 -I tools/hero.py   (needs Pillow)
It writes docs/site/shots/hero-light.png and hero-dark.png at scale 2.
Run it again after tools/shots.sh or a new phone picture changes a source.
To add a device, add a line to PHONES. The layout puts the phones in a
row on the right and makes the desktop window narrower to give them room.
No device covers another.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / "docs" / "site" / "shots"
FONT = ROOT / "assets" / "fonts" / "Inter-Regular.ttf"

W, H = 1660, 880          # device pixels; the page shows it at 830 x 440
MARGIN = 56
TITLE_H = 44              # the title bar that the script draws on the window
BEZEL = 14                # the border of a phone frame
GAP = 28                  # the space between two phones
SPACE = 48                # the space between the window and the first phone

# Each source is NAME-SCHEME.png. A name without a scheme part (for
# example a game with one look) uses one file for both schemes.
DESKTOPS = ["macos-gallery", "windows-gallery", "linux-gallery"]
TITLE = "Widget gallery"  # the title of examples/platform-gallery.tcl
PHONES = [
    "ios-gallery",
    "android-gallery",
]
PHONE_H = 720             # the height of a phone frame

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


def source(name, scheme):
    path = SHOTS / f"{name}-{scheme}.png"
    if not path.is_file():
        path = SHOTS / f"{name}.png"
    return Image.open(path).convert("RGBA")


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


def background(c):
    grad = Image.new("RGB", (1, H))
    for y in range(H):
        t = y / (H - 1)
        grad.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(c["bg_top"], c["bg_bottom"])))
    return grad.resize((W, H)).convert("RGBA")


def make(scheme):
    c = SCHEMES[scheme]
    canvas = background(c)
    phones = [source(n, scheme) for n in PHONES]

    sizes = []
    for img in phones:
        sh = PHONE_H - 2 * BEZEL
        sw = round(img.width * sh / img.height)
        sizes.append((sw + 2 * BEZEL, PHONE_H, sw, sh))
    row_w = sum(s[0] for s in sizes) + GAP * (len(sizes) - 1)

    # The window fills the rest of the width, and keeps the aspect ratio of its shot.
    name = next(n for n in DESKTOPS if (SHOTS / f"{n}-{scheme}.png").is_file())
    shot = source(name, scheme)
    framed = not name.startswith("linux-")
    if framed:
        # A macOS shot has the shadow of the system around the window. Keep
        # only the window, with its round corners, and draw one shadow here.
        box = shot.getchannel("A").point(lambda a: 255 if a > 250 else 0).getbbox()
        shot = shot.crop(box)
    title_h = 0 if framed else TITLE_H
    ww = W - 2 * MARGIN - row_w - SPACE
    wh = round(shot.height * ww / shot.width) + title_h
    if wh > H - 2 * MARGIN:
        wh = H - 2 * MARGIN
        ww = round((wh - title_h) * shot.width / shot.height)
    wx, wy = MARGIN, (H - wh) // 2
    shadow(canvas, (wx, wy, wx + ww, wy + wh), 14, c["shadow"])
    if framed:
        canvas.alpha_composite(shot.resize((ww, wh), Image.LANCZOS), (wx, wy))
    else:
        win = Image.new("RGBA", (ww, wh), c["title_bg"] + (255,))
        win.paste(shot.resize((ww, wh - title_h), Image.LANCZOS), (0, title_h))
        d = ImageDraw.Draw(win)
        d.line((0, title_h - 1, ww, title_h - 1), fill=c["line"], width=2)
        font = ImageFont.truetype(str(FONT), 22)
        d.text((ww // 2, title_h // 2), TITLE, font=font, fill=c["title_fg"], anchor="mm")
        canvas.paste(win, (wx, wy), rounded_mask(win.size, 14))
        ImageDraw.Draw(canvas).rounded_rectangle((wx, wy, wx + ww - 1, wy + wh - 1), 14, outline=c["line"], width=2)

    # The phones, from the right edge of the window to the right margin.
    x = W - MARGIN - row_w
    for img, (fw, fh, sw, sh) in zip(phones, sizes):
        y = (H - fh) // 2
        shadow(canvas, (x, y, x + fw, y + fh), 36, c["shadow"])
        frame = Image.new("RGBA", (fw, fh), c["bezel"] + (255,))
        screen = img.convert("RGB").resize((sw, sh), Image.LANCZOS)
        frame.paste(screen, (BEZEL, BEZEL), rounded_mask(screen.size, 22))
        canvas.paste(frame, (x, y), rounded_mask(frame.size, 36))
        x += fw + GAP

    out = SHOTS / f"hero-{scheme}.png"
    # Round the corners of the background, so the picture needs no border on a page.
    canvas.putalpha(rounded_mask(canvas.size, 28))
    canvas.save(out, optimize=True)
    print(f"wrote {out.relative_to(ROOT)} ({out.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    for s in SCHEMES:
        make(s)
