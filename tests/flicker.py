# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Reads the JSON of tests/flicker.mjs and fails on a layout shift or on a
# wrong frame in the box of a picture or of a live demo. In the box of a
# picture a frame may be empty (one flat color: the picture is not there
# yet) or equal the final frame. Another frame, or an empty frame after
# the final one, is a flicker that a person sees. A live demo has the same
# rule with its poster in place of the final frame, until its canvas runs.
# Two frames are equal when at most 1 % of the pixels differ by more than
# 24 levels in a channel. The frames before the end of the parse of the
# page do not count for a box: on a slow network the page draws the part
# of the HTML that has come, and the box of a picture can hold the edge of
# its card for a frame. The layout shift counts those frames too.
# Use: python3 tests/flicker.py FILE.json NAME
# Exit status: 0 pass, 1 fail.
import base64, io, json, sys
from PIL import Image, ImageChops

r = json.load(open(sys.argv[1]))
name = sys.argv[2]
if "error" in r:
    print(f"FAIL ({name}): the page gave no result ({r['error']})")
    sys.exit(1)


def png(b64):
    return Image.open(io.BytesIO(base64.b64decode(b64))).convert("RGB")


def differs(a, b):
    d = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 24 else 0)
    return d.histogram()[255] > 0.01 * a.size[0] * a.size[1]


def flat(a):
    """An empty box: at least 97 % of its pixels within 8 levels of its
    most common color. The grip of a window that the reader can resize
    sits in the corner of an empty frame."""
    n = a.size[0] * a.size[1]
    common = max(a.getcolors(n), key=lambda c: c[0])[1]
    near = ImageChops.difference(a, Image.new("RGB", a.size, common)).convert("L").point(lambda v: 255 if v <= 8 else 0)
    return near.histogram()[255] >= 0.97 * n


fail = 0
for d in r.get("demos", []):
    if d["live"] != "1":
        print(f"FAIL ({name}): the demo {d['id']} did not go live: {d['error'] or d['live'] or 'no state'}")
        fail = 1
shift = sum(s["value"] for s in r["shifts"] if not s["hadInput"])
if shift > 0:
    print(f"FAIL ({name}): a layout shift of {shift:.4f}")
    fail = 1
final = png(r["final"])
frames = [png(f["png"]) for f in r["frames"]]
times = [f["t"] for f in r["frames"]]
parsed = r.get("parsed") or 0


def check(area, frames, final):
    """A picture: each frame is empty or the final frame, and no empty
    frame comes after the final frame. Gives the first wrong frame."""
    seen = False
    for k, f in frames:
        got = f.crop(area)
        if not differs(got, final):
            seen = True
        elif not (flat(got) and not seen):
            return k, "after the final frame" if seen else "before the final frame"
    return None


def why(box, area, k):
    """The facts of a wrong frame, to tell a partial paint from a wrong
    picture: its time from the load of the picture, and the rows of the
    box that equal the final frame, that are empty, and that are neither."""
    got, want = frames[k].crop(area), final.crop(area)
    w, h = got.size
    kinds = []
    for y in range(h):
        g, f = got.crop((0, y, w, y + 1)), want.crop((0, y, w, y + 1))
        kinds.append("=" if not differs(g, f) else "_" if flat(g) else "x")
    runs = []
    for y, c in enumerate(kinds):
        if runs and runs[-1][0] == c:
            runs[-1][2] = y
        else:
            runs.append([c, y, y])
    rows = " ".join(f"{c}{a}-{b}" for c, a, b in runs[:12])
    loads = [l for l in r["loads"] if l["src"] == box["src"] and "at" in l]
    when = f"{(times[k] - loads[0]['at']) * 1000:+.0f} ms from its load" if loads else "no load seen"
    return f"frame {k} at {(times[k] - times[0]) * 1000:.0f} ms, {when}; rows (= final, _ empty, x other): {rows}"


for box in r["boxes"]:
    x, y = round(box["x"]), round(box["y"])
    area = (x, y, x + round(box["w"]), y + round(box["h"]))
    seq = [(k, f) for k, f in enumerate(frames) if f.size == final.size and times[k] >= parsed]
    if box["kind"].startswith("demo"):
        # A live demo: before it goes live, each frame is empty or the
        # poster (the last frame before it went live); in the first 0.3 s
        # after, each frame still equals the poster, so the canvas
        # replaces it with no change. Then the demo runs on its own.
        if not box["live"]:
            continue
        before = [(k, f) for k, f in seq if times[k] < box["live"]]
        after = [(k, f) for k, f in seq if box["live"] <= times[k] < box["live"] + 0.3]
        if not before:
            continue
        poster = before[-1][1].crop(area)
        bad = check(area, before, poster)
        if bad is None:
            for k, f in after:
                if differs(f.crop(area), poster):
                    bad = (k, "when the canvas took the place of the poster")
                    break
    else:
        bad = check(area, seq, final.crop(area))
    if bad:
        print(f"FAIL ({name}): frame {bad[0]} of {len(frames)} differs in the box {box['kind']} at {area} {bad[1]} ({box['src'].rsplit('/', 1)[-1]})")
        print(f"     {why(box, area, bad[0])}")
        fail = 1
srcs = {}
for l in r["loads"]:
    srcs.setdefault(l["src"].rsplit("-", 1)[0], set()).add(l["src"])
for base, got in srcs.items():
    if len(got) > 1:
        print(f"FAIL ({name}): one picture loaded {len(got)} sources: {sorted(s.rsplit('/', 1)[-1] for s in got)}")
        fail = 1
if not fail:
    print(f"ok   {name}: {len(frames)} frames, {len(r['boxes'])} boxes, no shift")
sys.exit(fail)
