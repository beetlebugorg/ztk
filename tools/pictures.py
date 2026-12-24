#!/usr/bin/env python3
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
"""The pictures of the docs that the build makes (ztk#831): the
screenshots of the examples, of the widget pages, of the games, and of the
observe panel. Each picture is a job: a run of ztk on the headless
backend with the CPU renderer, which writes the first frames with no
transitions, so the same program gives the same bytes.

A job has a key: the SHA-256 of the ztk program, the arguments, the
script, and each file that the job reads. The picture of a key stays in
a cache folder, so a build with no change runs no job, and a change of
the drawing code (a new program) makes each picture again. The jobs run
in parallel, one for each core.

    python3 -I tools/pictures.py [OUT]      (after: zig build)

OUT is the folder of the pictures, zig-out/pictures by default. The cache
is ZTK_PICTURE_CACHE, or the folder ztk-pictures in the cache of the user.
With ZTK_PICTURE_PRUNE=1, it removes each picture of the cache that this
run did not use (the CI cache).
It prints the count of pictures, the count that it made, and the time.
tools/build-docs.py calls make() for the site.
"""

import concurrent.futures
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# The examples with one picture each, in light and dark.
EXAMPLES = ["demo", "signin", "calculator", "settings", "dashboard", "gallery", "spreadsheet",
            "themes", "themes-classic", "counter", "flex-demo", "trip"]

# The pictures of the Linux pages: examples/platform-gallery.tcl in each
# state, with its scale and its words. These are renders of the headless
# backend, with no window frame.
GALLERY = [("", 2, []), ("-1x", 1, []), ("-tree", 2, ["tab=tree"]), ("-canvas", 2, ["tab=canvas"]),
           ("-menu", 2, ["menu=1"]), ("-focus", 2, ["focus=entry"]), ("-narrow", 2, ["size=390x844"])]

# The pictures of the game tutorials (docs/games/): a game of docs/toys/
# in a window of a size, then tools/game-shots.tcl, then the script of
# the picture, as game-NAME.png. The games draw their own colors, so one
# picture is right for the light and the dark scheme. A size with "phone"
# is a phone in landscape: the native host runs as on a touch screen.
GAMES = """
skatepond-clear|skatepond|480x270|start 0; frames 60; keys {down right}; frames 30
skatepond-bag|skatepond|480x270|start 3; cardOff $g(card); keys {right down}
skatepond-tap|skatepond|480x270|start 1; cardOff $g(card); tap 182 154; frames 12
skatepond-picker|skatepond|480x270|toy_restore {unlocked 5 stars {0 3 1 3 2 2 3 1}}; for {set n 0} {$n < 8} {incr n} { levelData $n }; picker 4
skatepond-iris|skatepond|480x270|start 17; frames 20
skatepond-jade|skatepond|480x270|start 21; cardOff $g(card); keys {down}
skatepond-violet|skatepond|480x270|start 34; cardOff $g(card); frames 120
skatepond-phone|skatepond|340x600|set toy(touch) 1; start 10; cardOff $g(card); frames 60
lamplighter-tabs|lamplighter|480x270|start 1; frames 30
lamplighter-lamp|lamplighter|480x270|start 0; frames 130; toy_input right press; frames 92; toy_input right release; frames 6
lamplighter-night|lamplighter|480x270|start 2; frames 150; set g(dark) 0.8; paint 0; frames 2
lamplighter-run|lamplighter|480x270|set toy(seed) 7; runStart; walk 420
lamplighter-street|lamplighter|480x270|playLevel 18; walk 260
lamplighter-picker|lamplighter|480x270|toy_restore {unlocked 5 best {0 21.4 1 30.2 2 44.9}}; picker 5
lamplighter-phone|lamplighter|phone 844x390|playLevel 7; walk 200
tinmoon-play|tinmoon|480x270|start 1; set heat 0.8; frames 150; set heat 0.5; frames 40
tinmoon-sky|tinmoon|480x270|start 24; flyPlan [lindex [skyOf 24] 5] 500
tinmoon-landed|tinmoon|480x270|start 9; flyPlan [lindex [skyOf 9] 5] 3000; frames 20
tinmoon-picker|tinmoon|480x270|toy_restore {unlocked 5 best {0 1210 1 980 2 760}}; picker 5
tinmoon-phone|tinmoon|phone 844x390|start 3; set heat 0.7; frames 200
"""

# The pages with widget shots: a line `<!-- widget: NAME; shot: SCRIPT -->`
# marks the next `tcl` block (docs/dev/widget-pages.md).
WIDGET_PAGES = ["docs/widgets/*.md", "docs/commands/*.md", "docs/toys.md", "docs/flex.md", "docs/platforms/linux/*.md", "docs/games/*/*.md"]

# The apps in a folder of their own, and the commands each one needs.
PROJECTS = [("vector", ["ztk::shortcut", "ztk::document"])]

SCHEMES = ("light", "dark")


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def job(file, args, frames, scale=2, scheme=None, script=None, cwd=None, reads=(), needs=()):
    """One picture: FILE in the output folder. ARGS are the words after
    the flags of ztk; SCRIPT, when given, is a script file that is the
    first word. READS are the files of the repo that the job reads.
    NEEDS are the commands that the program must have: a program
    without one of them, such as the release that the Docs run uses,
    makes no picture of the job."""
    return {"file": file, "args": args, "frames": frames, "scale": scale, "scheme": scheme,
            "script": script, "cwd": cwd, "reads": list(reads), "needs": list(needs)}


def missing_commands(ztk, names):
    """The commands of NAMES that the program ZTK does not have."""
    if not names:
        return set()
    with tempfile.TemporaryDirectory(prefix="ztk-picture-") as tmp:
        path = Path(tmp) / "needs.tcl"
        path.write_text("foreach n $argv { if {[info commands $n] eq {}} { puts $n } }\nexit\n", encoding="utf-8")
        r = subprocess.run([str(Path(ztk).resolve()), "--headless", str(path), *sorted(names)], cwd=tmp, capture_output=True, timeout=60)
        if r.returncode != 0:
            raise RuntimeError("the check of the commands of the pictures failed:\n" + r.stderr.decode("utf-8", "replace"))
        return set(r.stdout.decode("utf-8").split())


def widget_snippets():
    """The widget shots of the pages: NAME and the script, the last page
    wins for a name."""
    found = {}
    for pattern in WIDGET_PAGES:
        for page in sorted(ROOT.glob(pattern)):
            lines = page.read_text(encoding="utf-8").splitlines()
            for i, line in enumerate(lines):
                m = re.match(r"<!-- widget: ([a-z0-9-]+);.*?shot: (.*?) -->", line)
                if not m:
                    continue
                needs = re.search(r"; needs: ([^;]+?)\s*(?:;|-->)", line)
                body, on = [], False
                for rest in lines[i + 1:]:
                    if not on and rest.startswith("```tcl"):
                        on = True
                    elif on and rest.startswith("```"):
                        break
                    elif on:
                        body.append(rest)
                frames = re.search(r"; frames: (\d+);", line)
                found[m.group(1)] = (page, "wm geometry . 360x240\n" + "\n".join(body) + "\nupdate\n" + m.group(2) + "\n",
                                     int(frames.group(1)) if frames else 2, needs.group(1).split() if needs else [])
    return found


def jobs():
    """Each job of the pictures."""
    out = []
    examples = sorted(str(p.relative_to(ROOT)) for p in (ROOT / "examples").glob("*") if p.is_file())
    for name in EXAMPLES:
        for s in SCHEMES:
            out.append(job(f"{name}-{s}.png", [f"examples/{name}.tcl"], 1, scheme=s, reads=examples))
    # The apps that are a folder with a ztcl.project: NAME-SCHEME.png
    # from examples/NAME/main.tcl.
    for name, needs in PROJECTS:
        files = sorted(str(p.relative_to(ROOT)) for p in (ROOT / "examples" / name).rglob("*") if p.is_file())
        for s in SCHEMES:
            out.append(job(f"{name}-{s}.png", [f"examples/{name}/main.tcl"], 2, scheme=s, reads=files, needs=needs))
    for state, scale, words in GALLERY:
        for s in SCHEMES:
            out.append(job(f"linux-gallery{state}-{s}.png", ["examples/platform-gallery.tcl", *words], 10, scale=scale, scheme=s, reads=examples))
    for s in SCHEMES:
        out.append(job(f"flex-demo-narrow-{s}.png", ["examples/flex-demo.tcl", "narrow"], 1, scheme=s, cwd="examples", reads=examples))
    # The window of docs/styling.md before its stylesheet.
    plain = read("examples/trip.tcl").replace("ztk::style load trip.css\n", "")
    for s in SCHEMES:
        out.append(job(f"trip-plain-{s}.png", [], 1, scheme=s, script=plain))
    hero = "wm geometry . 360x240\n" + read("docs/site/hero.tcl") + "\nupdate\n"
    for s in SCHEMES:
        out.append(job(f"widget-hero-{s}.png", [], 2, scheme=s, script=hero))
    for game in sorted((ROOT / "docs" / "toys").glob("*.tcl")):
        text = game.read_text(encoding="utf-8")
        shot = next((m.group(1) for m in re.finditer(r"^# shot: (.*)$", text, re.M)), "")
        script = "wm geometry . 480x270\n" + text + "\nupdate\n" + shot + "\n"
        for s in SCHEMES:
            out.append(job(f"widget-toy-{game.stem}-{s}.png", [], 30, scheme=s, script=script))
    helpers = read("tools/game-shots.tcl")
    host = read("docs/toys/native/toyhost.tcl")
    for line in GAMES.strip().splitlines():
        name, game, size, script = line.split("|", 3)
        phone = size.startswith("phone")
        text = f"wm geometry . {size.removeprefix('phone ')}\n" + read(f"docs/toys/{game}.tcl") + "\n"
        if phone:
            text += "namespace eval ::toyhost { variable touch 1 }\n" + host + "\n"
        text += "update\n" + helpers + "\n" + script + "\n"
        # The host draws a frame of the title when it fits the game, so
        # the picture of a phone is the third frame.
        out.append(job(f"game-{name}.png", [], 3 if phone else 2, script=text))
    for name, (page, script, frames, needs) in widget_snippets().items():
        for s in SCHEMES:
            out.append(job(f"widget-{name}-{s}.png", [], frames, scheme=s, script=script, needs=needs))
    for view in ("overview", "frames"):
        for s in SCHEMES:
            out.append(job(f"observe-{view}-{s}.png", ["top", "-fixture", "tests/top/fixture.jsonl", "-freeze", "60", "-view", view],
                           4, scheme=s, reads=["tests/top/fixture.jsonl"]))
    return out


def cache_dir():
    if os.environ.get("ZTK_PICTURE_CACHE"):
        return Path(os.environ["ZTK_PICTURE_CACHE"])
    if sys.platform == "darwin":
        base = Path.home() / "Library" / "Caches"
    else:
        base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    return base / "ztk-pictures"


def program_hash(ztk):
    h = hashlib.sha256()
    with open(ztk, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def key_of(j, program):
    h = hashlib.sha256(program.encode())
    for part in (j["file"], repr(j["args"]), str(j["frames"]), str(j["scale"]), str(j["scheme"]), str(j["cwd"]), j["script"] or ""):
        h.update(part.encode() + b"\0")
    for rel in j["reads"]:
        h.update(rel.encode() + b"\0" + (ROOT / rel).read_bytes() + b"\0")
    return h.hexdigest()


def run(j, ztk, dest):
    """Runs the job, and writes its picture to DEST."""
    with tempfile.TemporaryDirectory(prefix="ztk-picture-") as tmp:
        # A word that names a file of the repo gets its full path, and the
        # job runs in the empty folder TMP, so a game that saves its state
        # there starts with no state at each run.
        args = [str(ROOT / a) if (ROOT / a).is_file() else a for a in j["args"]]
        if j["script"] is not None:
            path = Path(tmp) / "shot.tcl"
            path.write_text(j["script"], encoding="utf-8", newline="\n")
            args = [str(path), *args]
        shot = Path(tmp) / "shot.png"
        cmd = [str(ztk), "--headless", *(["--dark"] if j["scheme"] == "dark" else []), "--scale", str(j["scale"]),
               "--exit-after-frames", str(j["frames"]), "--screenshot", str(shot), *args]
        env = dict(os.environ, ZTK_NO_ANIMATION="1")
        r = subprocess.run(cmd, cwd=ROOT / j["cwd"] if j["cwd"] else tmp, env=env, capture_output=True, timeout=120)
        err = [line for line in r.stderr.decode("utf-8", "replace").splitlines()
               if not line.startswith("frames: ") and not line.startswith("ztk: slow frame ")]
        if r.returncode != 0 or err or not shot.is_file():
            raise RuntimeError(f"the picture {j['file']} failed: {' '.join(cmd[-len(args) - 1:])}\n" + "\n".join(err))
        shutil.move(str(shot), dest)


def make(out, ztk=None, log=print):
    """Makes each picture in OUT, from the cache or with a run. Gives the
    list of the files."""
    ztk = Path(ztk or next(ROOT / "zig-out" / "bin" / n for n in ("ztk", "ztk.exe") if (ROOT / "zig-out" / "bin" / n).exists()))
    start = time.monotonic()
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    cache = cache_dir()
    cache.mkdir(parents=True, exist_ok=True)
    program = program_hash(ztk)
    todo, made = [], 0
    all_jobs = jobs()
    names = [j["file"] for j in all_jobs]
    if len(set(names)) != len(names):
        raise RuntimeError("two jobs of the pictures write the same file")
    missing = missing_commands(ztk, {n for j in all_jobs for n in j["needs"]})
    if missing:
        log(f"pictures: {ztk} has no {', '.join(sorted(missing))}: no picture of the jobs that need them")
        all_jobs = [j for j in all_jobs if not missing.intersection(j["needs"])]
    # The site drops the image of a page that links a picture of this list.
    skipped = sorted(set(names) - {j["file"] for j in all_jobs})
    (out / "skipped.txt").write_text("".join(f"{n}\n" for n in skipped))
    for j in all_jobs:
        cached = cache / f"{key_of(j, program)}.png"
        if cached.is_file():
            shutil.copyfile(cached, out / j["file"])
        else:
            todo.append((j, cached))
    with concurrent.futures.ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        futures = {pool.submit(run, j, ztk, cached.with_suffix(".tmp")): (j, cached) for j, cached in todo}
        for f in concurrent.futures.as_completed(futures):
            j, cached = futures[f]
            f.result()
            os.replace(cached.with_suffix(".tmp"), cached)
            shutil.copyfile(cached, out / j["file"])
            made += 1
    # With ZTK_PICTURE_PRUNE=1 (CI), the cache keeps only the pictures of
    # this run, so a saved cache does not grow at each change.
    if os.environ.get("ZTK_PICTURE_PRUNE") == "1":
        keep = {key_of(j, program) + ".png" for j in all_jobs}
        for f in cache.iterdir():
            if f.name not in keep:
                f.unlink()
    log(f"pictures: {len(all_jobs)} pictures, {made} made, {len(all_jobs) - made} from the cache, in {time.monotonic() - start:.1f} s")
    return names


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "zig-out" / "pictures"
    try:
        make(out)
    except (RuntimeError, StopIteration, subprocess.TimeoutExpired) as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
