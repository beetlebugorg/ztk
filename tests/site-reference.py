# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks that a reader finds the command reference of a built site
# (ztk#820): reference/index.html exists and links to the page of each
# entry of docs/reference/, each page has a link to reference/ in its top
# bar and in its left menu, and sitemap.xml and llms.txt list each page.
# Use: python3 -I tests/site-reference.py SITE_FOLDER
# Exit status: 0 pass, 1 fail.
import posixpath
import re
import sys
from pathlib import Path

site = Path(sys.argv[1])
root = Path(__file__).resolve().parent.parent
bad = []
names = []
for src in sorted((root / "docs" / "reference").glob("*.tcl")):
    m = re.search(r"^command (\S+)", src.read_text(encoding="utf-8"), re.M)
    if m:
        names.append(m.group(1))
slugs = {n: n.replace("::", "-") for n in names}
index = site / "reference" / "index.html"
if not index.is_file():
    bad.append("reference/index.html is missing")
else:
    text = index.read_text(encoding="utf-8")
    for n, s in slugs.items():
        if f'href="{s}/"' not in text:
            bad.append(f"reference/index.html: no link to the page of {n} ({s}/)")
sitemap = (site / "sitemap.xml").read_text(encoding="utf-8")
llms = (site / "llms.txt").read_text(encoding="utf-8")
for n, s in slugs.items():
    if not (site / "reference" / s / "index.html").is_file():
        bad.append(f"reference/{s}/: no page for {n}")
    if f"/reference/{s}/<" not in sitemap:
        bad.append(f"sitemap.xml: no reference/{s}/")
    if f"/reference/{s}/)" not in llms:
        bad.append(f"llms.txt: no reference/{s}/")
for page in ("overview", "widgets/basic", "reference/button"):
    text = (site / page / "index.html").read_text(encoding="utf-8")
    def to(href):
        return posixpath.normpath(posixpath.join(page + "/", href)) + "/"
    top = re.search(r'<nav class="bb-links".*?</nav>', text, re.S)
    link = top and re.search(r'href="([^"]+)" title="Command reference"[^>]*>Reference</a>', top.group(0))
    if not link or to(link.group(1)) != "reference/":
        bad.append(f"{page}/: the top bar has no link to reference/")
    side = re.search(r'<aside class="sidebar">.*?</aside>', text, re.S)
    link = side and re.search(r'<summary>Command reference</summary>\s*<a class="item" href="([^"]+)"', side.group(0))
    if not link or to(link.group(1)) != "reference/":
        bad.append(f"{page}/: the left menu has no group Command reference with reference/")
for line in bad:
    print(f"FAIL: reference: {line}")
if not bad:
    print(f"ok: reference: the index page links to {len(names)} commands, and the top bar and the menu link to it")
sys.exit(1 if bad else 0)
