#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Build the ztk docs site from the Markdown files.

Usage: python3 tools/build-docs.py [output folder]

The landing page is docs/site/index.html. The docs pages come from the
Markdown files, and all pages use docs/site/site.css. The build makes the
pictures of tools/pictures.py, puts them with the stored pictures of
docs/site/shots (docs/dev/pictures.md), and copies all of them to
assets/shots. An image on a page must be one of these files. The build needs markdown-it-py
(tools/docs-requirements.txt). It stops with an error for a link to a
missing page or a missing anchor, and for a missing image, also on the
landing page.

A line `<!-- live -->`, `<!-- showcase: WxH; narrow: WxH -->` (an app in
the page itself, wide and with no toolbar, see assets/showcase.js), or `<!-- widget: NAME; shot: SCRIPT -->` before a
`tcl` block makes the block a live snippet (docs/dev/interactive-docs.md).
The build writes a figure with the code and the shot widget-NAME-light.png
and widget-NAME-dark.png, and the page loads assets/live.js. An image
paragraph of the same shot just before the marker goes into the figure.
A marker can have `title: TEXT;` before `shot:`, for the overview grid.
A marker can have `resize: MINxMIN-MAXxMAX;` before `shot:`: the window
gets a grip and the buttons Narrow and Wide, and the reader can resize it
between the two sizes in logical pixels.
The line `<!-- toy-play: NAME -->` becomes the game docs/toys/NAME.tcl in
its frame (assets/toys.js), for the first page of its tutorial. The
steps of a tutorial (toys/GAME/STEP/) show in the sidebar only on the
pages of their game.
Each snippet shows in a window with a title bar. The title is the
`wm title .` of the code, else `window: TEXT` of a marker such as
`<!-- live; window: TEXT -->`, else the card title or the heading.
The line `<!-- widget-grid -->` in docs/widgets/README.md becomes a grid
with a card for each widget snippet of the widget pages.

A line `<!-- figure: NAME | ALT | CAPTION -->` is a picture of a
platform page: docs/site/shots/NAME-light.png with NAME-dark.png for the
dark scheme, or NAME.png in both schemes. The build shows the picture at
half its size in pixels, with the caption under it. With no such file,
the line shows nothing, so a page can name a picture before the picture
exists (docs/dev/platform-shots.md). Two or more such lines in one
paragraph, with no blank line between them, are a row of pictures side
by side, such as the screens of a phone.

A sidebar group of the form `PART/NAME`, such as `Platforms/macOS`, is a
section of PART: the sidebar shows PART once, and each section under it
closed, except the section of the page. A page of docs/platforms/ gets a
list "On this page" of its h2 headings when it has four or more.

The lines `<!-- tabs -->`, `<!-- tab: NAME -->`, and `<!-- end tabs -->`
make a tab group, for example one tab for each language. The reader
selects a tab, and assets/tabs.js selects the tab of the same name in
each other group and keeps the choice for the next page.

A widget in the Tcl format of the reference (docs/reference/NAME.tcl,
tools/refdoc.tcl, the same file as in ztcl) gets static HTML pages: one
at reference/NAME/ with its option table, and one for each widget
command at reference/NAME/SUB/. `refdoc.tcl pages` renders them on the
ztk program of zig-out/bin, so build ztk first. A link of a Markdown page
to docs/reference/NAME.tcl goes to the page of the widget. The build
writes sitemap.xml with each page, and then checks each page of the
output: a title, a meta description, one h1, a canonical link to its
own URL, and a line in the sitemap.

Each link to a URL of the site (SITE) must reach a page, an anchor, or a
file of the output. A README.md outside docs/ links to a page of the site
by its URL, and a link there to the Markdown file of a page is an error.
The rows "On" of the table of capabilities of SECURITY.md must be the
capabilities that src/main.zig turns on with no flag.
"""

import hashlib
import html
import json
import os
import posixpath
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from markdown_it import MarkdownIt


# The script of the head, before the first paint (ztk#715): the theme of
# the button from localStorage; with a forced theme, the media of each
# <source> of a dark or light picture as the parser adds it, so a picture
# loads its source of that theme first (assets/kit/bb.js does this
# at DOMContentLoaded); and the class "ready" on each picture when it has
# loaded and decoded, so site.css shows a picture whole and never in
# parts: a picture that is not decoded yet can draw tile by tile.
THEME_HEAD = ('<script>(function(){var d=document.documentElement,t=null;d.classList.add("js");'
              'try{t=localStorage.getItem("beetlebug-theme")}catch(e){}'
              'if(t=="light"||t=="dark"){d.dataset.theme=t;'
              'var o=new MutationObserver(function(rs){rs.forEach(function(r){r.addedNodes.forEach(function(n){'
              'if(n.tagName=="SOURCE"&&/prefers-color-scheme/.test(n.media)){n.dataset.media=n.media;'
              'n.media=/dark/.test(n.media)==(t=="dark")?"all":"not all"}})})});'
              'o.observe(d,{childList:true,subtree:true});'
              'document.addEventListener("DOMContentLoaded",function(){o.disconnect()})}'
              'function f(e){var i=e.target;if(i.tagName!="IMG")return;var g=function(){i.classList.add("ready")};'
              'e.type=="load"&&i.decode?i.decode().then(g,g):g()}'
              'document.addEventListener("load",f,true);document.addEventListener("error",f,true)})()</script>'
              '<script src="https://beetlebug.org/kit/menu.js" defer></script>')
ROOT = Path(__file__).resolve().parent.parent
REPO = "https://github.com/beetlebugorg/ztk"
SITE = "https://beetlebug.org/ztk/"

# The pages of commands that a TOML entry of the reference links to with
# `cmd:NAME`, for a command with no entry.
COMMAND_PAGES = {
    "label": "widgets/basic/", "frame": "widgets/basic/", "checkbutton": "widgets/toggles/",
    "radiobutton": "widgets/toggles/", "ttk::button": "widgets/ttk/", "bind": "widgets/basic/",
}

# Source file, page folder, sidebar group, sidebar title. Plans, task
# lists, and reports are in docs/dev/ and are not part of the site.
# The apps of the site that run from a bundle: the folder, the files of
# `ztk bundle` with the main script first, the style sheet for ::app_css,
# the text of the still picture, and the pictures of the folder that
# become NAME-live-light.png and NAME-live-dark.png of assets/shots. Each
# app has a page of its own that it fills (app_page, assets/app.js,
# #965): its folder, title, and meta description, the page it links
# back to, and the text of the link to it under the still picture
# (`<!-- app: NAME; size: WxH -->`, app_figure).
APPS = {
    "observe": {
        "dir": "examples/observe-mock",
        "files": ["main.tcl", "data.tcl", "charts.tcl", "app.css"],
        "css": "app.css",
        "alt": "The observe panel of a made-up program: a toolbar, tiles of the event loop, memory, and the network, the list of views, a table of the interpreters and threads with sparklines, and a timeline at the bottom.",
        "still": "shots/observe-overview-live-{scheme}.png",
        "page": "observe/app/",
        "title": "The observe panel, live (made-up data)",
        "description": "The model of the observe panel of ztk as one WebAssembly file, with made-up data, in the whole window.",
        "back": ("observe/live/", "The observe panel, live"),
        "link": "Open the live panel",
    },
}

PAGES = [
    ("README.md", "overview/", "Start", "Overview"),
    ("docs/install.md", "install/", "Start", "Install"),
    ("docs/quickstart.md", "quickstart/", "Start", "Quick start"),
    ("docs/why-ztk.md", "why/", "Start", "Why ztk?"),
    ("docs/apps.md", "apps/", "Start", "Runs on ztk"),
    ("docs/differences.md", "differences/", "Start", "Differences from Tk"),
    ("docs/reference/README.md", "reference/", "Command reference", "All commands"),
    ("docs/sheets/README.md", "sheets/", "Command reference", "Contact sheets"),
    ("docs/sheets/cursors.md", "sheets/cursors/", "Command reference", "Sheet: cursors"),
    ("docs/sheets/reliefs.md", "sheets/reliefs/", "Command reference", "Sheet: reliefs"),
    ("docs/cli.md", "cli/", "Build an app", "Run and bundle"),
    ("docs/projects.md", "projects/", "Build an app", "Run a project"),
    ("docs/runtimes.md", "runtimes/", "Build an app", "Runtimes"),
    ("docs/styling.md", "styling/", "Build an app", "Styling and themes"),
    ("docs/animation.md", "animation/", "Build an app", "Animation"),
    ("docs/game-loop.md", "game-loop/", "Build an app", "Games: the loop and actions"),
    ("docs/drag-and-drop.md", "drag-and-drop/", "Build an app", "Drag and drop"),
    ("docs/i18n.md", "i18n/", "Build an app", "Translations"),
    ("SECURITY.md", "security/", "Build an app", "Security model"),
    ("docs/wasm-apps.md", "wasm-apps/", "Build an app", "Rust, Go, or JavaScript"),
    ("docs/wasm/abi.md", "wasm/abi/", "Build an app", "The tk interface of wasm"),
    ("docs/wasm/native.md", "wasm/native/", "Build an app", "The native interface of wasm"),
    ("docs/python-tkinter.md", "python-tkinter/", "Build an app", "Python tkinter"),
    ("docs/web.md", "web/", "Build an app", "On the web"),
    ("docs/web-port.md", "web-port/", "Build an app", "Put an app on the web"),
    ("docs/embedding.md", "embedding/", "Build an app", "Embed in Zig"),
    ("docs/widgets/geometry.md", "widgets/geometry/", "Layout", "pack, grid, and place"),
    ("docs/flex.md", "flex/", "Layout", "Flex layout"),
    ("docs/widgets/README.md", "widgets/", "Widgets", "All widgets"),
    ("docs/make.md", "make/", "Widgets", "Make a widget"),
    ("docs/widgets/basic.md", "widgets/basic/", "Widgets", "Frames, labels, and buttons"),
    ("docs/widgets/toggles.md", "widgets/toggles/", "Widgets", "Check and radio buttons"),
    ("docs/widgets/entry.md", "widgets/entry/", "Widgets", "Entry and spinbox"),
    ("docs/widgets/range.md", "widgets/range/", "Widgets", "Scale and scrollbar"),
    ("docs/widgets/listbox.md", "widgets/listbox/", "Widgets", "Listbox"),
    ("docs/widgets/canvas.md", "widgets/canvas/", "Widgets", "Canvas"),
    ("docs/widgets/text.md", "widgets/text/", "Widgets", "Text"),
    ("docs/widgets/tree.md", "widgets/tree/", "Widgets", "Tree"),
    ("docs/widgets/panes.md", "widgets/panes/", "Widgets", "Panes and tabs"),
    ("docs/widgets/dialogs.md", "widgets/dialogs/", "Widgets", "Dialogs"),
    ("docs/widgets/menus.md", "widgets/menus/", "Widgets", "Menus"),
    ("docs/widgets/terminal.md", "widgets/terminal/", "Widgets", "Terminal"),
    ("docs/widgets/ttk.md", "widgets/ttk/", "Widgets", "Themed widgets (ttk)"),
    ("docs/platforms/phones.md", "platforms/phones/", "Platforms", "Touch and the screen"),
    ("docs/platforms/ios/README.md", "platforms/ios/", "Platforms/iOS", "Overview"),
    ("docs/platforms/ios/install.md", "platforms/ios/install/", "Platforms/iOS", "Install"),
    ("docs/platforms/ios/develop.md", "platforms/ios/develop/", "Platforms/iOS", "Develop"),
    ("docs/platforms/ios/widgets.md", "platforms/ios/widgets/", "Platforms/iOS", "Widgets"),
    ("docs/platforms/ios/menus.md", "platforms/ios/menus/", "Platforms/iOS", "Menus"),
    ("docs/platforms/ios/features.md", "platforms/ios/features/", "Platforms/iOS", "iOS features"),
    ("docs/platforms/ios/limits.md", "platforms/ios/limits/", "Platforms/iOS", "Limits"),
    ("docs/platforms/android/README.md", "platforms/android/", "Platforms/Android", "Overview"),
    ("docs/platforms/android/install.md", "platforms/android/install/", "Platforms/Android", "Install"),
    ("docs/platforms/android/develop.md", "platforms/android/develop/", "Platforms/Android", "Develop"),
    ("docs/platforms/android/widgets.md", "platforms/android/widgets/", "Platforms/Android", "Widgets"),
    ("docs/platforms/android/menus.md", "platforms/android/menus/", "Platforms/Android", "Menus"),
    ("docs/platforms/android/features.md", "platforms/android/features/", "Platforms/Android", "Android features"),
    ("docs/platforms/android/limits.md", "platforms/android/limits/", "Platforms/Android", "Limits"),
    ("docs/platforms/macos/README.md", "platforms/macos/", "Platforms/macOS", "Overview"),
    ("docs/platforms/macos/install.md", "platforms/macos/install/", "Platforms/macOS", "Install"),
    ("docs/platforms/macos/develop.md", "platforms/macos/develop/", "Platforms/macOS", "Develop"),
    ("docs/platforms/macos/widgets.md", "platforms/macos/widgets/", "Platforms/macOS", "Widgets"),
    ("docs/platforms/macos/menus.md", "platforms/macos/menus/", "Platforms/macOS", "Menus"),
    ("docs/platforms/macos/features.md", "platforms/macos/features/", "Platforms/macOS", "macOS features"),
    ("docs/platforms/macos/limits.md", "platforms/macos/limits/", "Platforms/macOS", "Limits"),
    ("docs/platforms/linux/README.md", "platforms/linux/", "Platforms/Linux", "Overview"),
    ("docs/platforms/linux/install.md", "platforms/linux/install/", "Platforms/Linux", "Install"),
    ("docs/platforms/linux/develop.md", "platforms/linux/develop/", "Platforms/Linux", "Develop"),
    ("docs/platforms/linux/widgets.md", "platforms/linux/widgets/", "Platforms/Linux", "Widgets"),
    ("docs/platforms/linux/menus.md", "platforms/linux/menus/", "Platforms/Linux", "Menus"),
    ("docs/platforms/linux/features.md", "platforms/linux/features/", "Platforms/Linux", "Linux features"),
    ("docs/platforms/linux/limits.md", "platforms/linux/limits/", "Platforms/Linux", "Limits"),
    ("docs/platforms/windows/README.md", "platforms/windows/", "Platforms/Windows", "Overview"),
    ("docs/platforms/windows/install.md", "platforms/windows/install/", "Platforms/Windows", "Install"),
    ("docs/platforms/windows/develop.md", "platforms/windows/develop/", "Platforms/Windows", "Develop"),
    ("docs/platforms/windows/widgets.md", "platforms/windows/widgets/", "Platforms/Windows", "Widgets"),
    ("docs/platforms/windows/menus.md", "platforms/windows/menus/", "Platforms/Windows", "Menus"),
    ("docs/platforms/windows/features.md", "platforms/windows/features/", "Platforms/Windows", "Windows features"),
    ("docs/platforms/windows/limits.md", "platforms/windows/limits/", "Platforms/Windows", "Limits"),
    ("docs/agents.md", "agents/", "Tools", "For agents"),
    ("docs/debugging.md", "debugging/", "Tools", "Debugging"),
    ("docs/observe.md", "observe/", "Tools", "Watch a running app"),
    ("docs/observe-live.md", "observe/live/", "Tools", "The observe panel, live"),
    ("docs/debug/visual-diff.md", "debugging/visual-diff/", "Tools", "Visual diffs"),
    ("docs/debug/input.md", "debugging/input/", "Tools", "Drive a window"),
    ("docs/debug/sources.md", "debugging/sources/", "Tools", "Option sources and geometry"),
    ("docs/debug/trace.md", "debugging/trace/", "Tools", "Traces"),
    ("docs/debug/frames.md", "debugging/frames/", "Tools", "Slow frames"),
    ("docs/debug/mcp.md", "debugging/mcp/", "Tools", "MCP tools"),
    ("docs/debug-a-form.md", "debugging/form/", "Tools", "Debug a form"),
    ("docs/code-claude.md", "code-claude/", "Tools", "Claude Code in a window"),
    ("docs/replay.md", "replay/", "Tools", "Watch it get built"),
    ("docs/commands/README.md", "commands/", "Commands", "All commands"),
    ("docs/usecases/README.md", "usecases/", "Use cases", "All use cases"),
    ("docs/usecases/outliner.md", "usecases/outliner/", "Use cases", "A large desktop app"),
    ("docs/usecases/everywhere.md", "usecases/everywhere/", "Use cases", "Desktop, web, and phones"),
    ("docs/usecases/plugins.md", "usecases/plugins/", "Use cases", "Plugins in a sandbox"),
    ("docs/usecases/dashboards.md", "usecases/dashboards/", "Use cases", "Dashboards and tools"),
    ("docs/usecases/wasm.md", "usecases/wasm/", "Use cases", "Rust, Go, and JavaScript"),
    ("docs/usecases/agents.md", "usecases/agents/", "Use cases", "UIs for agents"),
    ("docs/toys.md", "toys/", "Learn with games", "The games"),
    ("docs/games/skatepond/README.md", "toys/skatepond/", "Learn with games", "Skate Pond"),
    ("docs/games/skatepond/pond.md", "toys/skatepond/pond/", "Learn with games", "1. Draw the pond"),
    ("docs/games/skatepond/slide.md", "toys/skatepond/slide/", "Learn with games", "2. Slide on the ice"),
    ("docs/games/skatepond/tap.md", "toys/skatepond/tap/", "Learn with games", "3. Tap and swipe"),
    ("docs/games/skatepond/bag.md", "toys/skatepond/bag/", "Learn with games", "4. The bag"),
    ("docs/games/skatepond/screens.md", "toys/skatepond/screens/", "Learn with games", "5. Screens"),
    ("docs/games/skatepond/levels.md", "toys/skatepond/levels/", "Learn with games", "6. Levels from a seed"),
    ("docs/games/skatepond/themes.md", "toys/skatepond/themes/", "Learn with games", "7. Themes"),
    ("docs/games/skatepond/everywhere.md", "toys/skatepond/everywhere/", "Learn with games", "8. Save and run everywhere"),
    ("docs/games/skatepond/yours.md", "toys/skatepond/yours/", "Learn with games", "9. Make it yours"),
    ("docs/games/lamplighter/README.md", "toys/lamplighter/", "Learn with games", "Lamplighter"),
    ("docs/games/lamplighter/streets.md", "toys/lamplighter/streets/", "Learn with games", "1. Streets as tabs"),
    ("docs/games/lamplighter/sky.md", "toys/lamplighter/sky/", "Learn with games", "2. Paint the night"),
    ("docs/games/lamplighter/jump.md", "toys/lamplighter/jump/", "Learn with games", "3. Run and jump"),
    ("docs/games/lamplighter/run.md", "toys/lamplighter/run/", "Learn with games", "4. The endless street"),
    ("docs/games/lamplighter/yours.md", "toys/lamplighter/yours/", "Learn with games", "5. Make it yours"),
    ("docs/games/tinmoon/README.md", "toys/tinmoon/", "Learn with games", "Tin Moon"),
    ("docs/games/tinmoon/widgets.md", "toys/tinmoon/widgets/", "Learn with games", "1. The burner and the fuel"),
    ("docs/games/tinmoon/world.md", "toys/tinmoon/world/", "Learn with games", "2. A world wider than the window"),
    ("docs/games/tinmoon/fly.md", "toys/tinmoon/fly/", "Learn with games", "3. Wind, lift, and a drag"),
    ("docs/games/tinmoon/bot.md", "toys/tinmoon/bot/", "Learn with games", "4. A bot proves each sky"),
    ("docs/games/tinmoon/yours.md", "toys/tinmoon/yours/", "Learn with games", "5. Make it yours"),
    ("docs/performance.md", "performance/", "Project", "Performance"),
    ("docs/faq.md", "faq/", "Project", "FAQ"),
    ("docs/mascot.md", "mascot/", "Project", "The mascot"),
    ("docs/hangar-floor.md", "hangar-floor/", "Project", "How the project is run"),
    ("CHANGELOG.md", "changelog/", "Project", "Changelog"),
    ("CONTRIBUTING.md", "contributing/", "Project", "Contributing"),
]
# The command reference: one page for each command of ztk, in the
# sections of the sidebar. tools/check-commands.py checks that each
# registered command has a page and that each page has the same headings.
COMMANDS = [
    ("Geometry managers", ["flex"]),
    ("The ztk module", ["ztk::has", "ztk::platform", "ztk::limit", "ztk::clock", "ztk::game", "ztk::animate", "ztk::style", "ztk::class",
                       "ztk::tooltip", "ztk::toast", "ztk::terminal", "ztk::dnd", "tkdnd::drop_target",
                       "ztk::debug", "ztk::tree", "ztk::snapshot", "ztk::photo", "ztk::inject", "ztk::wasm::run",
                       "ztk::wasm::widget", "ztk::wasm::item", "ztk::wasm::view"]),
    ("Share", ["ztk::share::sheet"]),
    ("Desktop", ["ztk::tray", "ztk::taskbar", "ztk::recent", "ztk::hotkey"]),
    ("Windows", ["ztk::win::backdrop", "ztk::win::fileassoc", "ztk::win::jumplist", "ztk::win::thumbbar"]),
    ("macOS", ["ztk::mac::dockmenu", "ztk::mac::tabbing", "ztk::mac::titlebar", "ztk::mac::lookup"]),
    ("iOS", ["ztk::ios", "ztk::ios::app", "ztk::ios::alert", "ztk::ios::photos", "ztk::ios::NavigationStack", "ztk::ios::TabScreen",
             "ztk::ios::Screen",
             "ztk::ios::ListScreen", "ztk::ios::Label", "ztk::ios::Image", "ztk::ios::Button", "ztk::ios::Switch",
             "ztk::ios::Segmented", "ztk::ios::Picker",
             "ztk::ios::TextField", "ztk::ios::TextView", "ztk::ios::Stack", "ztk::ios::TkScreen", "ztk::ios::DatePicker"]),
    ("Android", ["ztk::android", "ztk::android::app", "ztk::android::alert", "ztk::android::NavigationStack",
                 "ztk::android::Screen", "ztk::android::ListScreen",
                 "ztk::android::Label", "ztk::android::Image", "ztk::android::Button", "ztk::android::Switch",
                 "ztk::android::Segmented", "ztk::android::Picker", "ztk::android::TextField",
                 "ztk::android::Stack"]),
]


def command_source(name):
    """The page of a command: ztk::NAME at docs/commands/NAME.md, and
    NS::NAME at docs/commands/NS/NAME.md, in lower case. A namespace with
    pages of its own, such as ztk::ios, has its page in README.md."""
    parts = name.split("::")
    parts = [p.lower() for p in (parts[1:] if parts[0] == "ztk" else parts)]
    if (ROOT / "docs/commands" / parts[-1]).is_dir():
        parts.append("README")
    return "docs/commands/" + "/".join(parts) + ".md"


def command_page(name):
    src = command_source(name)[len("docs/"):-len(".md")]
    return (src[: -len("README")] if src.endswith("/README") else src + "/")


at = next(i for i, p in enumerate(PAGES) if p[0] == "docs/commands/README.md") + 1
PAGES[at:at] = [(command_source(n), command_page(n), f"Commands/{section}", n) for section, names in COMMANDS for n in names]
# One command reference (ztk#1214): the rail and the index page reference/
# show the commands of docs/commands/ in the list of the reference. flex is
# in the area "Geometry managers" with pack, grid, and place; the ztk::
# commands of all platforms are in the area "The ztk module"; the commands of one
# platform come last, in one list "Platform commands" (the platform names
# are in the part Platforms of the rail). The pages keep their URLs; the rail has no part "Commands".
ZTK_GROUPS = [(section, [(n, command_page(n)) for n in names]) for section, names in COMMANDS if section != "Geometry managers"]
REF_EXTRA_AREA = {"flex": "geometry", **{n: "ztk" for n, _ in ZTK_GROUPS[0][1]}}
CMD_PAGES = {command_page(n) for _, names in COMMANDS for n in names} | {"commands/"}


def command_summaries():
    """The summary of each command of docs/commands/README.md, by page."""
    out = {}
    for m in re.finditer(r"^- \[`([^`]+)`\]\(([^)]+)\)[^:]*: (.+)$", (ROOT / "docs/commands/README.md").read_text(encoding="utf-8"), re.M):
        out[m.group(1)] = m.group(3).strip()
    return out


PAGES.append(("docs/references/README.md", "references/", "References", "All references"))
for ref in sorted((ROOT / "docs/references").glob("*.md")):
    if ref.name != "README.md":
        title = ref.read_text(encoding="utf-8").splitlines()[0].lstrip("# ")
        PAGES.append((f"docs/references/{ref.name}", f"references/{ref.stem}/", "References", title))
# The areas of the reference, in the order of `setting areas` of
# docs/reference/_settings.tcl: the key of each, and its title. Each entry
# of docs/reference/ names its area (`area KEY`), and the index page
# reference/ and the rail show one heading for each area (ztk#1001).
REF_AREAS = [
    ("windows", "Windows and toplevels"),
    ("widgets", "Widgets"),
    ("ttk", "Themed widgets"),
    ("geometry", "Geometry managers"),
    ("canvas", "Canvas"),
    ("text", "Text"),
    ("images", "Images"),
    ("events", "Events and bindings"),
    ("styles", "Fonts, options, and styles"),
    ("dialogs", "Dialogs"),
    ("system", "Platform and system"),
    ("ztk", "The ztk module"),
]


# The guide page of each command of docs/reference/. The guide page links
# to the reference pages of its commands under its title, and each of
# those pages links back to it. A command with no guide page, such as
# bind or wm, is in no list.
REF_GUIDES = {
    "widgets/basic/": ["frame", "label", "button", "labelframe", "message", "toplevel", "bell", "destroy"],
    "widgets/toggles/": ["checkbutton", "radiobutton"],
    "widgets/entry/": ["entry", "spinbox", "clipboard"],
    "widgets/range/": ["scale", "scrollbar"],
    "widgets/listbox/": ["listbox"],
    "widgets/canvas/": ["canvas", "image"],
    "widgets/text/": ["text", "selection"],
    "widgets/tree/": ["ttk::treeview"],
    "widgets/panes/": ["panedwindow", "ttk::panedwindow", "ttk::notebook"],
    "widgets/dialogs/": ["tk_messageBox", "tk_getOpenFile", "tk_getSaveFile", "tk_chooseDirectory", "tk_chooseColor"],
    "widgets/menus/": ["menu", "menubutton", "ttk::menubutton", "tk_popup"],
    "widgets/ttk/": ["ttk::button", "ttk::checkbutton", "ttk::radiobutton", "ttk::label", "ttk::frame", "ttk::labelframe",
                     "ttk::entry", "ttk::combobox", "ttk::spinbox", "ttk::scale", "ttk::scrollbar", "ttk::progressbar",
                     "ttk::separator", "ttk::sizegrip"],
    "widgets/geometry/": ["pack", "grid", "place"],
    "styling/": ["ttk::style", "option", "font"],
    "game-loop/": ["ztk::game"],
}


def ref_areas():
    """The area of each entry of docs/reference/, by the name of the
    entry. The setting areas of _settings.tcl must list the keys of
    REF_AREAS in the same order."""
    folder = ROOT / "docs" / "reference"
    setting = re.search(r"^setting areas \{([^}]*)\}", (folder / "_settings.tcl").read_text(encoding="utf-8"), re.M)
    if setting is None or setting.group(1).split() != [key for key, _ in REF_AREAS]:
        raise SystemExit("docs/reference/_settings.tcl: the setting areas must list the keys of REF_AREAS of tools/build-docs.py, in order")
    out = {}
    for f in sorted(folder.glob("*.tcl")):
        if f.name == "_settings.tcl":
            continue
        text = f.read_text(encoding="utf-8")
        name = re.search(r"^\w+ (\S+) \{$", text, re.M)
        area = re.search(r"^    area (\S+)$", text, re.M)
        if name is None or area is None:
            raise SystemExit(f"docs/reference/{f.name}: no entry with an area")
        out[name.group(1)] = area.group(1)
    return out


def ref_order(tops):
    """The top pages of the reference in the order of the rail and of the
    index: by area, then by name. Each is (area, page)."""
    area_of = ref_areas()
    keys = [key for key, _ in REF_AREAS]
    for p in tops:
        if p["title"] not in area_of:
            raise SystemExit(f"reference: no area for {p['title']}")
    return sorted(((area_of[p["title"]], p) for p in tops), key=lambda ap: (keys.index(ap[0]), ap[1]["title"].lower()))


# Old page folders and their new place.
REDIRECTS = {
    "npm/": "web/#install-from-npm",
    "release/": "changelog/",
    "plan/": f"{REPO}/blob/main/docs/dev/plan.md",
    "tk-size/": f"{REPO}/blob/main/docs/dev/tk-size.md",
    "review/": f"{REPO}/blob/main/docs/dev/review.md",
    "tasks/": f"{REPO}/blob/main/docs/dev/tasks/README.md",
    "stage2-tasks/": f"{REPO}/blob/main/docs/dev/stage2-tasks/README.md",
    "toys/backspin/": "toys/",
    "macos/": "platforms/macos/",
    "linux/": "platforms/linux/",
    "windows/": "platforms/windows/",
    "ios/": "platforms/ios/",
    "android/": "platforms/android/",
    "mobile/": "platforms/phones/",
    "commands/win/": "commands/#windows",
}
for folder in ("tasks", "stage2-tasks"):
    for task in sorted((ROOT / "docs/dev" / folder).glob("[0-9]*.md")):
        REDIRECTS[f"{folder}/{task.stem}/"] = f"{REPO}/blob/main/docs/dev/{folder}/{task.name}"
# The sidebar shows each group closed, except the group of the page.
FOLDED = {section for _, _, section, _ in PAGES if "/" not in section}
PAGE_OF = {src: page for src, page, _, _ in PAGES}

SITE_DIR = ROOT / "docs" / "site"
# The pictures of the site: the stored files of docs/site/shots and the
# pictures that tools/pictures.py makes. main() sets the folder.
SHOTS = SITE_DIR / "shots"
TOY_DIR = ROOT / "docs" / "toys"


def slug(text):
    text = re.sub(r"[^\w\- ]", "", text.lower()).strip()
    return re.sub(r" +", "-", text)


def step_of(page):
    """The folder of the game of a step page of a game tutorial, such as
    toys/skatepond/ for toys/skatepond/pond/, or None."""
    m = re.fullmatch(r"(toys/[a-z]+/)[a-z-]+/", page)
    return m.group(1) if m else None


def inline_text(token):
    return "".join(c.content for c in (token.children or []) if c.type in ("text", "code_inline"))


def put_after_h1(body, text):
    """The body with TEXT after its first h1, or at its start."""
    at = body.find("</h1>")
    return body[:at + 5] + "\n" + text + body[at + 5:] if at >= 0 else text + body


# The header of each page: bb-header.html of the beetlebug site kit
# (docs/site/kit/, a copy of https://beetlebug.org/kit/). The site fills
# its links, and ztcl is the close site. A static page has
# <header class="bb-top" data-current="NAME"></header>, and the build puts
# the header there, with the link NAME marked.
KIT_DIR = SITE_DIR / "kit"
KIT_HEADER = (KIT_DIR / "bb-header.html").read_text(encoding="utf-8").strip()
HEADER_LINKS = [("widgets/", "Widgets", ""), ("toys/", "Games", ""), ("play/", "Playground", ""),
                ("reference/", "Reference", ' title="Command reference"'), ("overview/", "Docs", ' class="bb-keep"')]


# The search field of the top bar: the panel of Flight Manual
# (beetlebugorg/flight-manual) with `panel 1`: the search engine
# web/find.tcl and the view web/panel.tcl run in the WebAssembly build of
# ztcl (web/ztcl/ of Flight Manual), and web/panel.js only starts them.
# The build takes these files at the commit FM_PIN, and checks the
# SHA-256 of each, so the ztk site and the ztcl site have the same files.
# A change of the files in Flight Manual goes in with a change of FM_PIN
# and of FM_SEARCH. search_index() writes the index search.json in format
# 3 of lib/search.tcl of Flight Manual, and search_text() the text of
# each page, search.txt. site/search-ext.tcl is the extension of ztk: the
# synonyms of a query and the pane of a widget command (ztk#816).
FM_REPO = "https://github.com/beetlebugorg/flight-manual"
FM_PIN = "f2f164fcd5f0c21dadafad574871624cbfb4d395"
FM_SEARCH = {
    "find.tcl": "36b2e4ef237ba9b31b099aaec0119d5f9582de1aa5dc2a002c710c9595e5dc2b",
    "panel.tcl": "ffefc6d547c56d394bc4a1c257399731524ef914bb883649614c472ffa8f3565",
    "panel.js": "e4f92b8d396b914800dbde8ada354ee2396a065ab13633bbaa2901efb4da31fb",
    "panel.css": "a128e6041664063a9d3e62404a27bc8b2adc03b12d23745743fc22ad15500f3f",
    "ztcl/ztcl.mjs": "55fcfc560380d84f2bf1dabbfd260b685debc76c6f3877c17450be4d2a4b6a3b",
    "ztcl/ztcl-host.wasm": "8da6f4f870914d382f2cb5d77e7f008ebfb309736d887ae4ecde320d7b47ca42",
}


# "Make a widget" of Flight Manual (its plugin web/text2ui/plugin.tcl): the
# parser of a request (lib/text2ui/), the pane and the live widget
# (web/text2ui/), and the model text2ui-model.b64, at FM_PIN with the
# SHA-256 of each. The build copies them to assets/t2u/. The option
# table options.tcl is first, because lex.tcl reads it. The panel runs
# the Tcl files, so a request in the search field gets a first result
# "Make: ...", and the page make/ has the box of the fence make-widget.
# This moves into the build of Flight Manual of the site (docs/site/fm/)
# at the switch of the deploy.
FM_MAKE = {
    "lib/text2ui/options.tcl": "7292261a67d06957720883709befb7017b1af2a2cb26c235000b276a50726c28",
    "lib/text2ui/lex.tcl": "15e69a5241031b2d72b83fd5b0c0e61d5bd9403b7b9eb375174b55ab6dbfab79",
    "lib/text2ui/rules.tcl": "9bcd090b433af4913441cb407fa9392c00862d45638de853ebbf994d3a0c4860",
    "lib/text2ui/model.tcl": "7ecf1729f048c49e32fe730f682837b1d639b1c4296185cc81deb3d568b3072e",
    "lib/text2ui/search.tcl": "e45d70c29df3ff2a69caae114a3f1370104938a0135d67b2cc3c7cfd22e1ea52",
    "lib/text2ui/prior.tcl": "82d00c61030ca58eb8d1c9f4a118dfbb704ab99816583d49cef1484a5817797d",
    "lib/text2ui/scope.tcl": "eb80174b0b2b984a33656cb19594d6cb89d508860032df5ad59e9560404e7033",
    "lib/text2ui/calib.tcl": "26eeab4e796c190d2a2e391a05dc90fc7b800da5343f70e2e7e7dce6dfc2a01f",
    "lib/text2ui/hybrid.tcl": "9fe36b9f5486626c6d2a8534045d771a5a5acc8fc136d0cd55562d1d87a57737",
    "web/text2ui/make.tcl": "929b820179f4b27817e7f941ee0bad1e7e7877727eb2db5d4dd4fa45d498a7e0",
    "web/text2ui/live.js": "e2c77325225dd6a7a66b623adcd4a4e4d7e570254a67abeecf32e612d4df57ba",
    "web/text2ui/lamp.tcl": "d947583e81cdf8106abf561ef206af2f4c4aa513f842d75ca09e0ef57d1f74db",
    "web/text2ui/make.css": "85911cb8c8ee22a5ec26c39f3c2ed162849ebbc42cb892e187bc3a4d0bc9dceb",
    "text2ui-model.b64": "e70a3d1badfd1f5045b30969230af7beb6b774fdd63e640cf377e07a5d4aef5d",
}
MAKE_TCL = [f"assets/t2u/{Path(n).name}" for n in FM_MAKE if n.startswith("lib/")] + ["assets/t2u/make.tcl"]
MAKE_EXT = json.dumps({"tcl": MAKE_TCL + ["assets/search-ext.tcl"], "data": [["assets/t2u/model.b64", "t2u::web::model"]]}, separators=(",", ":"))


def search_files():
    """The folder of the search files of Flight Manual at FM_PIN, in
    zig-out/flight-manual. It fetches the commit with git when the folder
    has another commit, and stops the build when a file has another
    SHA-256."""
    fm = ROOT / "zig-out" / "flight-manual"
    have = subprocess.run(["git", "-C", str(fm), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip() \
        if (fm / ".git").is_dir() else ""
    if have != FM_PIN:
        shutil.rmtree(fm, ignore_errors=True)
        fm.mkdir(parents=True)
        for args in (["init", "-q"], ["fetch", "-q", "--depth", "1", FM_REPO, FM_PIN], ["checkout", "-q", "FETCH_HEAD"]):
            subprocess.run(["git", "-C", str(fm), *args], check=True)
    for name, want in FM_SEARCH.items():
        got = hashlib.sha256((fm / "web" / name).read_bytes()).hexdigest()
        if got != want:
            raise SystemExit(f"Flight Manual web/{name} at {FM_PIN}: SHA-256 {got}, not {want}")
    for name, want in FM_MAKE.items():
        got = hashlib.sha256((fm / name).read_bytes()).hexdigest()
        if got != want:
            raise SystemExit(f"Flight Manual {name} at {FM_PIN}: SHA-256 {got}, not {want}")
    return fm / "web"
SEARCH_FORM = ('<form class="search fm-search" role="search" action="{root}search/" method="get">'
               '<label class="visually-hidden" for="site-q">Search the pages</label>'
               '<input id="site-q" type="search" name="q" placeholder="Search" autocomplete="off" spellcheck="false">'
               '<kbd class="fm-hint" aria-hidden="true">/</kbd></form>'
               '<button class="fm-find" type="button" aria-label="Search"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" '
               'stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="7"/>'
               '<path d="m20 20-4-4"/></svg></button>')
SEARCH_KINDS = ["command", "option", "subcommand", "guide", "heading", "text"]
# Other words for a word of a query: the names of Tk for the names of
# other toolkits.
SEARCH_SYNONYMS = {"checkbox": ["checkbutton"], "dropdown": ["combobox", "menubutton"], "textbox": ["entry", "text"],
                   "slider": ["scale"], "spinner": ["spinbox"], "tree": ["treeview"], "table": ["treeview"],
                   "tab": ["notebook"], "tabs": ["notebook"], "dialog": ["toplevel", "tk_messagebox"],
                   "radio": ["radiobutton"], "progress": ["progressbar"], "splitter": ["panedwindow"], "regex": ["regexp"]}


def _stem(w):
    """The stem of a word, by the rules of fm::search::stem."""
    if len(w) <= 3:
        return w
    m = re.match(r"^(.+[^aeiou])ies$", w)
    if m:
        return m.group(1) + "y"
    m = re.match(r"^(.+?)(ing|ed)$", w)
    if len(w) > 5 and m:
        b = m.group(1)
        d = re.match(r"^(.*)([bdgklmnprt])\2$", b)
        return d.group(1) + d.group(2) if d else b
    m = re.match(r"^(.+(?:ss|sh|ch|x|z))es$", w)
    if m:
        return m.group(1)
    m = re.match(r"^(.+[^su])s$", w)
    return m.group(1) if m else w


def _code(body):
    """The first code block of the HTML of a section, for the pane of the
    panel: at most 4 lines and 160 characters."""
    m = re.search(r"<pre[^>]*>(.*?)</pre>", body, re.S)
    if not m:
        return ""
    t = html.unescape(re.sub(r"<[^>]*>", "", m.group(1))).rstrip()
    t = "\n".join(t.split("\n")[:4])
    return t[:160] + "…" if len(t) > 160 else t


def _example(body):
    """The first example of a reference page as "CODE => RESULT", for the
    pane of the panel: the lines of the first session of the first
    <pre class="ref-ex"> of the section Examples, else of the page."""
    at = body.find('<h2 id="examples"')
    m = re.search(r'<pre class="ref-ex"><code>(.*?)</code></pre>', body[at:] if at >= 0 else body, re.S)
    m = m or re.search(r'<pre class="ref-ex"><code>(.*?)</code></pre>', body, re.S)
    if not m:
        return ""
    code, out = [], []
    for line in html.unescape(re.sub(r"<[^>]*>", "", m.group(1))).split("\n"):
        if line.startswith("# ") and not code:
            continue
        if line.startswith("% "):
            if code:
                break
            code.append(line[2:])
        elif line.startswith("> ") and code and not out:
            code.append(line[2:])
        elif code:
            out.append(line)
    text = "\n".join(code)
    if not code or len(text) > 160:
        return ""
    result = "\n".join(out).strip()
    return f"{text} => {result}" if result and "\n" not in result and len(result) <= 80 else text


def search_text(rendered):
    """The text of search.txt: the plain text of each page on one line, at
    most 20,000 characters, in the order of the pages of the index. As in
    lib/search.tcl of Flight Manual, U+2029 ends each paragraph, item,
    row, heading, and code block, and " — " separates the cells of a row."""
    out = []
    for _, _, body in rendered:
        b = re.sub(r"</t[dh]>\s*<t[dh][^>]*>", " \u2014 ", body)
        b = re.sub(r"(</(?:p|li|tr|h[1-6]|pre|dd|dt|caption)>|<br\s*/?>)", "\\1\u2029", b)
        t = re.sub(r"[ \t\n\r]+", " ", html.unescape(re.sub(r"<[^>]*>", " ", b))).strip()
        t = re.sub(r"\s*\u2029[\s\u2029]*", "\u2029", t)
        out.append(t[:20000] + "\n")
    return "".join(out)


# The parts of the pages for the pane of the search panel, as
# fm::search::panes of lib/search.tcl of Flight Manual writes them:
# pane/N.txt for the page N, a Tcl dict of an anchor and HTML.
PANE_CAP = 2400
_VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}


def _tcl_word(text):
    """TEXT as one word of a Tcl list, with a backslash before each
    special character."""
    if text == "":
        return "{}"
    out = []
    for ch in text:
        if ch == "\n":
            out.append("\\n")
        elif ch == "\t":
            out.append("\\t")
        elif ch in ' \\{}[]$";\r':
            out.append("\\" + ch)
        else:
            out.append(ch)
    return "".join(out)


def _clean(body, page):
    for tag in ("script", "style", "iframe", "object", "embed", "form", "template", "button", "nav", "h1"):
        body = re.sub(rf"<{tag}\b.*?</{tag}>", "", body, flags=re.S | re.I)
    body = re.sub(r"<(?:input|link|meta)\b[^>]*>", "", body, flags=re.I)
    body = re.sub(r'\s(?:on[a-z]+|data-[a-z0-9-]+|role|tabindex|aria-label|style)="[^"]*"', "", body, flags=re.I)

    def link(m):
        u = m.group(2)
        if re.match(r"^[A-Za-z][A-Za-z0-9+.-]*:", u) or u.startswith("//"):
            return m.group(0)
        if u.startswith("#"):
            return f' {m.group(1)}="@ROOT@{page}{u}"'
        file, rest = re.match(r"^([^?#]*)(.*)$", u).groups()
        if file == "":
            to = page
        else:
            to = posixpath.normpath(posixpath.join(page, file))
            to = "" if to == "." else to + ("/" if file.endswith("/") else "")
        return f' {m.group(1)}="@ROOT@{to}{rest}"'
    return re.sub(r'\s(href|src)="([^"]*)"', link, body)


def _blocks(text):
    out, depth, start = [], 0, 0
    for m in re.finditer(r"<(/?)([A-Za-z][A-Za-z0-9]*)\b[^>]*>", text):
        a, b = m.start(), m.end()
        if m.group(1):
            depth -= 1
            if depth == 0:
                out.append(text[start:b])
                start = b
            depth = max(depth, 0)
            continue
        if depth == 0:
            if text[start:a].strip():
                out.append(text[start:a])
            start = a
        if m.group(2).lower() in _VOID or m.group(0).endswith("/>"):
            if depth == 0:
                out.append(m.group(0))
                start = b
            continue
        depth += 1
    if text[start:].strip():
        out.append(text[start:])
    return out


def _shorten(b, room):
    tb, te = b.find("<tbody"), b.rfind("</tbody>")
    if 0 <= tb < te:
        hb = b.find(">", tb)
        head, out = b[:hb + 1], b[:hb + 1]
        for tr in re.findall(r"<tr[^>]*>.*?</tr>", b[hb + 1:te], re.S):
            if len(out) + len(tr) > room and out != head:
                break
            out += tr
        return out + b[te:]
    m = re.match(r"<(ul|ol|dl)\b[^>]*>", b, re.I)
    if m and b.lower().endswith(f"</{m.group(1).lower()}>"):
        close = f"</{m.group(1)}>"
        out = m.group(0)
        for li in _blocks(b[len(m.group(0)):-len(close)]):
            if len(out) + len(li) > room and out != m.group(0):
                break
            out += li
        return out + close
    m = re.match(r"<pre[^>]*>(?:<code[^>]*>)?", b, re.I)
    if m and b.lower().endswith("</pre>"):
        close = "</code></pre>" if b.lower().endswith("</code></pre>") else "</pre>"
        keep, n = [], len(m.group(0))
        for line in b[len(m.group(0)):-len(close)].split("\n"):
            if n + len(line) > room and keep:
                break
            keep.append(line)
            n += len(line) + 1
        text = "\n".join(keep)
        opens = len(re.findall(r"<span\b", text)) - text.count("</span>")
        return m.group(0) + text + "</span>" * max(0, opens) + close
    m = re.match(r"<div\b[^>]*>", b, re.I)
    if m and b.lower().endswith("</div>") and len(_blocks(b[len(m.group(0)):-6])) == 1:
        inner = _shorten(b[len(m.group(0)):-6], room)
        return m.group(0) + inner + "</div>" if inner else ""
    return ""


def _cut(text, cap=PANE_CAP):
    out = ""
    for b in _blocks(text):
        if len(out) + len(b) <= cap:
            out += b
            continue
        room = cap - len(out)
        if room > cap // 3 or out == "":
            out += _shorten(b, max(room, cap // 2))
        break
    return out


def search_panes(rendered):
    """The files pane/N.txt: for each page, a Tcl dict of an anchor and
    the HTML of its part. The anchor "" is the top of the page with its
    sections Usage, Synopsis, Options, Arguments, Subcommands, and
    Examples; each other anchor is its section."""
    files = []
    for n, (page, _, body) in enumerate(rendered):
        body = _clean(body, page)
        hs = []
        for m in re.finditer(r'<h([1-6])\b[^>]*?\sid="([^"]*)"[^>]*>', body):
            close = body.find(f"</h{m.group(1)}>", m.end())
            if close >= 0:
                hs.append((m.start(), close + 5, int(m.group(1)), m.group(2)))
        ends, nxt = [0] * len(hs), [len(body)] * 7
        for k in range(len(hs) - 1, -1, -1):
            ends[k] = min(nxt[1:hs[k][2] + 1])
            nxt[hs[k][2]] = hs[k][0]
        parts = {}
        top = _cut(body[:hs[0][0]] if hs else body)
        for k, (a, b, level, hid) in enumerate(hs):
            sec = body[b:ends[k]]
            parts[hid] = _cut(sec)
            if re.match(r"^(usage|synopsis|options|arguments|subcommands|examples)$", hid.lower()):
                head = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]*>", " ", body[a:b]))).strip()
                top += f'<p class="fm-h">{html.escape(head, quote=False)}</p>' + _cut(sec)
        if len(top) < 300 and hs:
            top += parts[hs[0][3]]
        parts[""] = top
        text = " ".join(_tcl_word(k) + " " + _tcl_word(re.sub(r'\sid="[^"]*"', "", v)) for k, v in parts.items())
        files.append((f"pane/{n}.txt", text))
    return files


def _plain(text):
    """The plain text of HTML, with no tags, on one line."""
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]*>", " ", text))).strip()


def _b36(n):
    digits = "0123456789abcdefghijklmnopqrstuvwxyz"
    out = ""
    while True:
        out = digits[n % 36] + out
        n //= 36
        if n == 0:
            return out


def search_index(rendered, sections, descriptions):
    """The text of search.json in format 3 of Flight Manual: an entry for
    each command, subcommand, option, guide page, and heading, the words
    of each page with their counts, the length of each page, the stems,
    and the synonyms. The data of a command is its first example, and the
    data of a page or a heading its first code block. rendered is a list
    of (page, title, body), sections the group of each guide page, and
    descriptions the meta description of each page."""
    entries, plist, heads, post, groups, lens = [], [], [], {}, [], []
    for n, (page, title, body) in enumerate(rendered):
        ref = page.startswith("reference/") and page != "reference/"
        group = "Reference" if ref else sections.get(page, "Pages").split("/")[0]
        if group not in groups:
            groups.append(group)
        desc = _plain(descriptions.get(page, ""))
        title = _plain(title)
        plist.append([page, title, desc, groups.index(group)])
        if ref:
            kind = "command" if page.count("/") == 2 else "subcommand"
            m = re.search(r'<pre class="ref-syn"><code>(.*?)</code></pre>', body, re.S)
            line = html.unescape(re.sub(r"<[^>]*>", "", m.group(1).split("\n")[0])).strip() if m else desc
            ex = _example(body)
            entries.append([SEARCH_KINDS.index(kind), page, "", title, line] + ([ex] if ex else []))
            for oid, inner, lead in re.findall(r'<h3 id="(-[^"]+)">(.*?)</h3><p class="ref-lead">(.*?)</p>', body, re.S):
                entries.append([SEARCH_KINDS.index("option"), page, html.unescape(oid), f"{title} {_plain(inner).split()[0] if _plain(inner) else oid}", _plain(lead)])
        else:
            hs = list(re.finditer(r'<h[23] id="([^"]*)">(.*?)</h[23]>', body, re.S))
            code = _code(body[:hs[0].start()] if hs else body)
            entries.append([SEARCH_KINDS.index("guide"), page, "", title, desc] + ([code] if code else []))
            for k, h in enumerate(hs):
                text = _plain(h.group(2))
                heads.append([n, html.unescape(h.group(1)), text])
                code = _code(body[h.end():hs[k + 1].start() if k + 1 < len(hs) else len(body)])
                entries.append([SEARCH_KINDS.index("heading"), page, html.unescape(h.group(1)), text, title] + ([code] if code else []))
        words = re.findall(r"\w{2,32}", (title + " " + _plain(body)).lower())
        count = {}
        for w in words:
            count[w] = count.get(w, 0) + 1
        for w, c in count.items():
            post.setdefault(w, []).append((n, c))
        lens.append(len(words))
    total = len(rendered)
    common, words = [], {}
    for w in sorted(post):
        pages = post[w]
        if total >= 20 and len(pages) * 2 > total:
            common.append(w)
            continue
        last, steps, tfs = 0, [], ""
        for n, c in pages:
            steps.append(_b36(n - last))
            tfs += _b36(min(c, 35))
            last = n
        words[w] = ",".join(steps) + ";" + tfs
    forms = {}
    for w in list(post) + common:
        st = _stem(w)
        if st != w:
            forms.setdefault(st, set()).add(w)
    stems = {st: sorted(ws) for st, ws in forms.items()}
    return json.dumps({"v": 3, "panes": 1, "kinds": SEARCH_KINDS, "entries": entries, "groups": groups, "pages": plist,
                       "heads": heads, "common": common, "words": words, "lens": lens, "stems": stems,
                       "synonyms": SEARCH_SYNONYMS}, ensure_ascii=False, separators=(",", ":"))


# The GitHub mark as a link to the repository: the slot {{repo}} of
# Flight Manual (fm::build::repolink), for {{REPO}} of bb-header.html.
REPO_LINK = ('<a class="repo" href="https://github.com/beetlebugorg/ztk" aria-label="GitHub" title="The source on GitHub">'
             '<svg width="20" height="20" viewBox="0 0 16 16" fill="currentColor" aria-hidden="true"><path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27.68 0 1.36.09 2 .27 1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.013 8.013 0 0016 8c0-4.42-3.58-8-8-8z"/></svg></a>')


def header(root, current):
    """Returns the header of the kit for a page at root ("../" for each
    level), with the link named current marked as the page."""
    mark = ' aria-current="page"'
    links = "".join(f'<a href="{root}{href}"{attr}{mark if name == current else ""}>{name}</a>'
                    for href, name, attr in HEADER_LINKS)
    here = 'href="https://beetlebug.org/ztk/"'
    # The kit has a short menu: {{SELF}} is the link of the site, and
    # menu.js puts the whole menu (kit/menu.html) in it at run time.
    self_link = ('<a href="https://beetlebug.org/ztk/" aria-current="page"><span class="bb-glyph">tk</span>'
                 '<span class="bb-name">ztk</span><small>Tk in Zig</small></a>')
    return (KIT_HEADER.replace("{{SELF}}", self_link).replace(here + ">", here + mark + ">", 1)
            .replace("{{SEARCH}}", SEARCH_FORM.format(root=root), 1)
            .replace("{{REPO}}", REPO_LINK)
            .replace("{{HERE_URL}}", root or "./").replace("{{GLYPH}}", "tk").replace("{{HERE_NAME}}", "ztk")
            .replace("{{LINKS}}", links).replace("{{SIBS}}", '<a class="bb-sib" href="https://beetlebug.org/ztcl/">ztcl</a>'))


def rel(from_page, to_page):
    path = posixpath.relpath(to_page or ".", from_page or ".")
    return "./" if path == "." else path.rstrip("/") + "/"


MARK = re.compile(r"^<!-- (live(?:; .*)?|showcase: \d+x\d+; narrow: \d+x\d+|widget: ([a-z0-9-]+);.*) -->$")
# The title of a window: `wm title . TEXT` of the code.
WM_TITLE = re.compile(r'^wm title \. (?:"([^"$\[\\]*)"|\{([^}]*)\}|([^\s"{$\[\\]+))\s*$', re.M)


def window_title(code, *fallbacks):
    """The text of the title bar of an example window: the `wm title` of
    the code, or else the first fallback that is not empty."""
    m = WM_TITLE.search(code)
    if m:
        return next(g for g in m.groups() if g is not None)
    return next((f for f in fallbacks if f), "ztk")


def demo_bar(resize):
    """The bar under a live example: its tag and the controls that
    assets/live.js wires up by data-act. They are in the page, with the
    texts of live.js, so the bar has its final size from the first paint
    (ztk#715). Narrow and Wide are for a window with data-resize."""
    lo, hi = (resize.split("-") + [""])[:2] if resize else ("", "")
    b = lambda act, text, title, extra="": (f'<button type="button" data-act="{act}" title="{html.escape(title, quote=True)}"{extra}>'
                                           f'{text}</button>')
    out = ['<span class="ld-tag">Live</span>']
    if resize:
        out.append(b("narrow", "Narrow", f"Make the window {lo.split('x')[0]} pixels wide"))
        out.append(b("wide", "Wide", f"Make the window {hi.split('x')[0]} pixels wide"))
    out += [
        b("reset", "Reset", "Put back the code of the page"),
        '<a data-act="play" title="Open this code in the playground">Playground</a>',
        b("share", "Copy link", "Copy a link to this code in the playground"),
        '<select data-act="renderer" title="The renderer of the window" aria-label="Renderer">'
        '<option value="auto">Auto</option><option value="webgpu">WebGPU</option>'
        '<option value="webgl2">WebGL 2</option><option value="cpu">CPU</option></select>',
        '<select data-act="theme" title="The theme of the window" aria-label="Theme">'
        '<option value="modern">Modern</option><option value="classic">Classic Tk</option></select>',
        b("stress", "Stress", "Add 1,000 labels that change in each frame, and watch the frame time", ' aria-pressed="false"'),
        b("xray", "X-ray", "Show the box of each widget and the cells of each grid", ' aria-pressed="false"'),
        b("inspect", "Inspect", "Point at a widget to see its options; click it to edit them", ' aria-pressed="false"'),
        b("console", "Console", "Type Tcl commands, such as ztk::debug explain, into the running window", ' aria-pressed="false"'),
        '<span class="ld-hud" data-act="hud" aria-live="off"></span>',
    ]
    return f'<figcaption class="ld-bar">{"".join(out)}</figcaption>'


def title_bar(title):
    """The title bar of an example window: the title, and three window
    controls that are drawn by site.css and are only a picture."""
    return (f'<div class="ld-wbar"><span class="ld-wtitle">{html.escape(title)}</span>'
            '<span class="ld-wctl" aria-hidden="true"><i class="min"></i><i class="max"></i><i class="close"></i></span></div>')


# The forms of command text (WRITING.md#commands-in-the-docs).
# A capital word of a synopsis is a placeholder.
CAPS = re.compile(r"\b[A-Z][A-Z0-9_]*(?:-[A-Z0-9_]+)*\b")


def synopsis_html(text):
    out, pos = [], 0
    for m in CAPS.finditer(text):
        out += [html.escape(text[pos:m.start()]), f"<var>{html.escape(m.group(0))}</var>"]
        pos = m.end()
    return "".join(out) + html.escape(text[pos:])


def command_block(tokens, idx):
    """The HTML of a block with a form of its own, or None.

    The `tcl` block after the heading Synopsis is a synopsis, as on a page
    of the reference. A `console` block is a session of the shell: each
    line that starts with `$ ` is a command, and the other lines are its
    output. The prompt is not part of a copy of the text."""
    t = tokens[idx]
    lang = t.info.strip().split(" ")[0]
    if lang == "tcl" and idx >= 2 and tokens[idx - 1].type == "heading_close" and tokens[idx - 2].content == "Synopsis":
        return f'<pre class="ref-syn"><code>{synopsis_html(t.content.rstrip(chr(10)))}</code></pre>\n'
    if lang == "console":
        lines = []
        for line in t.content.rstrip("\n").split("\n"):
            if line.startswith("$ "):
                lines.append(f'<span class="ref-p">$ </span>{html.escape(line[2:])}')
            else:
                lines.append(html.escape(line))
        return f'<pre class="ref-ex session"><code>{chr(10).join(lines)}</code></pre>\n'
    return None


def heading_vars(body):
    """Marks the placeholders of a heading that is one synopsis in code."""
    return re.sub(r"(<h3[^>]*><code>)([^<]*)(</code></h3>)",
                  lambda m: m.group(1) + synopsis_html(html.unescape(m.group(2))) + m.group(3), body)


class Build:
    live = None

    def __init__(self):
        self.md = MarkdownIt("commonmark", {"html": False}).enable("table").enable("strikethrough")
        plain = self.md.renderer.rules.get("fence")
        def fence(tokens, idx, options, env):
            t = tokens[idx]
            if t.meta.get("live"):
                return self.live_figure(t.meta, t.content, env["root"])
            return command_block(tokens, idx) or plain(tokens, idx, options, env)
        self.md.renderer.rules["fence"] = fence
        # The pages of the apps of APPS (app_page) have no anchors.
        self.anchors = {app["page"]: set() for app in APPS.values()}
        self.tab_groups = 0
        self.links = []
        # The links to a URL of the site: (source, path, anchor).
        self.site_links = []

    def widgets(self):
        """The widget snippets of the widget pages, for the overview grid:
        (name, title, kind, page, anchor) in the order of PAGES."""
        found = []
        for src, page, _, _ in PAGES:
            if not src.startswith("docs/widgets/") or src.endswith("README.md"):
                continue
            for t in self.live_blocks(src, self.md.parse((ROOT / src).read_text(encoding="utf-8"))):
                if t.type == "fence" and t.meta.get("live") and t.meta["name"] and t.meta.get("shot") \
                        and not t.meta["name"].startswith("toy-"):
                    words = [line.split()[0] for line in t.content.splitlines() if line.strip() and not line.startswith("#")]
                    words = [w for w in words if w not in ("set", "proc", "bind", "after", "foreach", "wm")]
                    kind = "ztk" if any(w in ("ztk::terminal", "ztk::tooltip") for w in words) else "ttk" if words and words[0].startswith("ttk::") else "Tk"
                    found.append((t.meta["name"], t.meta["title"], kind, page, t.meta["id"]))
        return found

    def grid(self, page):
        """The overview grid: one card for each widget snippet."""
        root = rel(page, "")
        cards = []
        for name, title, kind, other, anchor in self.widgets():
            self.links.append(("docs/widgets/README.md", other, anchor))
            cards.append(
                f'<a class="wcard" href="{rel(page, other)}#{anchor}">'
                f'<picture><source srcset="{root}assets/shots/widget-{name}-dark.png" media="(prefers-color-scheme: dark)">'
                f'<img src="{root}assets/shots/widget-{name}-light.png" width="360" height="240" alt="" loading="lazy"></picture>'
                f'<span class="wname">{html.escape(title)}</span><span class="wkind">{kind}</span></a>')
        return f'<div class="wgrid">{"".join(cards)}</div>\n'

    def render(self, src, page):
        text = (ROOT / src).read_text(encoding="utf-8")
        if src == "CHANGELOG.md":
            # The entries of changes/ that no release has moved yet.
            sys.path.insert(0, str(ROOT / "tools"))
            import changelog
            found = [t for _, t in changelog.entries(ROOT)]
            if found:
                text = changelog.with_entries(text, found)
        tokens = self.live_blocks(src, self.md.parse(text))
        for t in tokens:
            if t.type == "fence" and t.info.strip() == "make-widget":
                # The box of "Make a widget" (the fence of web/text2ui/plugin.tcl
                # of Flight Manual): the text is the first request.
                q = html.escape(t.content.strip(), quote=True)
                t.type = "html_block"
                t.content = ('<div class="t2u-page" data-fm-start>\n<label>Make a widget <input class="t2u-q" type="text" '
                             f'value="{q}" placeholder="a blue button that says Action" autocomplete="off" spellcheck="false"></label>\n'
                             '<div class="t2u-out" aria-live="polite"></div>\n</div>\n')
        for i, t in enumerate(tokens):
            m = re.match(r"^<!-- replay: ([a-z0-9-]+) -->$", t.content.strip()) if t.type == "inline" else None
            if m:
                # A replay (docs/site/replays/NAME.json, assets/replay.js) and the live snippet that it drives.
                rec = json.loads((SITE_DIR / "replays" / f"{m.group(1)}.json").read_text(encoding="utf-8"))
                first = next(s["script"] for s in rec["steps"] if "script" in s)
                root = rel(page, "")
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.children = "html_block", None
                t.content = (f'<div class="replay" data-src="{root}assets/replays/{m.group(1)}.json"><h2 class="rp-title">{html.escape(rec["title"])}</h2></div>'
                             + self.live_figure({"live": True, "name": None, "id": f"live-replay-{m.group(1)}"}, first, root)
                             + f'<script type="module" src="{root}assets/replay.js"></script>\n')
                continue
            if t.type == "inline" and t.content.strip() == "<!-- mascot -->":
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.children = "html_block", None
                t.content = self.mascot_cards(rel(page, ""))
                continue
            m = re.match(r"^<!-- app: ([a-z-]+); size: (\d+)x(\d+) -->$", t.content.strip()) if t.type == "inline" else None
            if m:
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.children = "html_block", None
                t.content = self.app_figure(src, m, rel(page, ""))
                continue
            m = re.match(r"^<!-- toy-(picker|card: ([a-z]+)|play: ([a-z]+)) -->$", t.content.strip()) if t.type == "inline" else None
            if m:
                # The games: the picker of the Toys page, a card of a widget
                # page, or one game to play on the page of its tutorial.
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.children = "html_block", None
                if m.group(1) == "picker":
                    t.content = self.toy_picker(page)
                elif m.group(2):
                    t.content = self.toy_card(page, m.group(2))
                else:
                    t.content = self.toy_play(page, m.group(3))
                continue
            m = re.match(r"^<!-- stage: (toy-[a-z0-9-]+) -->$", t.content.strip()) if t.type == "inline" else None
            if m:
                # A build replay of a toy on a stage of fixed size (assets/stage.js):
                # the steps, the code of the step, and the handheld of the toy.
                name = m.group(1)
                rec = json.loads((SITE_DIR / "replays" / f"{name}.json").read_text(encoding="utf-8"))
                first = next(s["script"] for s in rec["steps"] if "script" in s)
                root = rel(page, "")
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.children = "html_block", None
                fig = self.live_figure({"live": True, "name": name, "id": f"live-stage-{name}"}, first, root)
                t.content = (f'<section class="stage" data-src="{root}assets/replays/{name}.json" tabindex="0" '
                             f'aria-label="{html.escape(rec["title"])}. Left and Right step, Space plays.">'
                             '<div class="st-bar"><button type="button" class="st-prev" aria-label="Previous step">&#9664;</button>'
                             '<button type="button" class="st-play">Play</button>'
                             '<button type="button" class="st-next" aria-label="Next step">&#9654;</button>'
                             '<input type="range" class="st-range" min="0" max="0" value="0" aria-label="Step">'
                             '<span class="st-label" aria-live="polite"></span></div>'
                             '<ol class="st-steps" aria-label="The prompts and the answers"></ol>'
                             '<div class="st-code" aria-label="The code of the step"><pre><code></code></pre></div>'
                             f'<div class="st-view">{fig}<div class="st-mark" aria-hidden="true"><span></span></div></div>'
                             f'</section><script type="module" src="{root}assets/stage.js"></script>'
                             f'<script type="module" src="{root}assets/showcase.js"></script>\n')
                continue
            fig_re = r"^<!-- figure: ([a-z0-9-]+) \| (.+?) \| (.+) -->$"
            lines = t.content.strip().split("\n") if t.type == "inline" else []
            row = [re.match(fig_re, l.strip()) for l in lines] if len(lines) > 1 else []
            if row and all(row):
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.children = "html_block", None
                t.content = '<div class="pfig-row">' + "".join(self.figure(page, *r.groups()) for r in row) + "</div>\n"
                continue
            m = re.match(fig_re, t.content.strip()) if t.type == "inline" else None
            if m:
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.children = "html_block", None
                t.content = self.figure(page, *m.groups())
                continue
            if t.type == "inline" and t.content.startswith("<picture>"):
                # The first picture of the README: a light and a dark file, as GitHub shows them.
                dark = re.search(r'<source media="\(prefers-color-scheme: dark\)" srcset="([^"]+)">', t.content)
                light = re.search(r'<img src="([^"]+)" width="(\d+)" alt="([^"]+)">', t.content)
                if not dark or not light:
                    raise SystemExit(f"{src}: a <picture> needs a dark <source> and an <img> with src, width, and alt")
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.children = "html_block", None
                t.content = (f'<p class="hero-pic"><picture><source media="(prefers-color-scheme: dark)" '
                             f'srcset="{self.image(src, page, dark.group(1))}">'
                             f'<img src="{self.image(src, page, light.group(1))}" width="{light.group(2)}" '
                             f'alt="{light.group(3)}"></picture></p>\n')
                continue
            if t.type == "inline" and t.content.strip() == "<!-- widget-grid -->":
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.content, t.children = "html_block", self.grid(page), None
                continue
            m = re.fullmatch(r"<!-- (sheet: ([a-z]+)|same: ([a-z0-9_-]+) ([a-z0-9_-]+): (.+)) -->", t.content.strip()) if t.type == "inline" else None
            if m:
                # A contact sheet and the notes of its equal cells (sheet_fill).
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.children = "html_block", None
                if m.group(2):
                    t.content = f'<div data-sheet="{m.group(2)}"></div>\n'
                else:
                    note = re.sub(r"`([^`]+)`", r"<code>\1</code>", html.escape(m.group(5), quote=False))
                    t.content = f'<div data-same="{m.group(3)} {m.group(4)}">{note}</div>\n'
                continue
            if t.type == "inline" and re.fullmatch(r"<!--.*?-->", t.content.strip(), re.S):
                # Another comment of the Markdown, such as the note of a
                # generator at the top of a page: no text on the page.
                tokens[i - 1].type = tokens[i + 1].type = "html_block"
                tokens[i - 1].content, tokens[i + 1].content = "", ""
                t.type, t.content, t.children = "html_block", "", None
        ids, seen, title = set(), {}, None
        for i, token in enumerate(tokens):
            if token.type == "heading_open":
                text = inline_text(tokens[i + 1])
                title = title or text
                base = slug(text)
                n = seen.get(base, 0)
                seen[base] = n + 1
                anchor = base if n == 0 else f"{base}-{n}"
                token.attrSet("id", anchor)
                ids.add(anchor)
            if token.type == "inline":
                for child in token.children or []:
                    if child.type == "link_open":
                        child.attrSet("href", self.link(src, page, child.attrGet("href")))
                    if child.type == "image":
                        child.attrSet("src", self.image(src, page, child.attrGet("src")))
        for token in tokens:
            if token.type == "fence" and token.meta.get("live"):
                anchor = token.meta["id"]
                if anchor in ids:
                    raise SystemExit(f"{src}: two live snippets have the id {anchor}")
                ids.add(anchor)
        self.anchors[page] = ids
        body = self.md.renderer.render(tokens, self.md.options, {"root": rel(page, "")})
        if src.startswith("docs/platforms/"):
            body = self.onpage(tokens, body)
        body = body.replace("<table>", '<div class="table"><table>').replace("</table>", "</table></div>")
        body = self.example_shots(body)
        body = self.more(src, body)
        body = self.tabs(src, body)
        return title or src, heading_vars(self.alerts(body))

    def tabs(self, src, body):
        """`<!-- tabs -->`, a `<!-- tab: NAME -->` line before the content
        of each tab, and `<!-- end tabs -->` make a tab group. A radio
        input selects a tab, so the group works with no script.
        assets/tabs.js selects the same name in each group of the site."""
        def group(m):
            self.tab_groups += 1
            parts = re.split(r"<p>&lt;!-- tab: (.+?) --&gt;</p>", m.group(1))
            if parts[0].strip() or len(parts) < 3:
                raise SystemExit(f"{src}: <!-- tabs --> needs a <!-- tab: NAME --> line first")
            out = ['<div class="tabs">']
            for n in range(1, len(parts), 2):
                name, key = parts[n], f"tabs{self.tab_groups}-{n // 2}"
                checked = " checked" if n == 1 else ""
                out.append(f'<input type="radio" name="tabs{self.tab_groups}" id="{key}" data-tab="{name}"{checked}>'
                           f'<label for="{key}">{name}</label><div class="tab">{parts[n + 1]}</div>')
            return "\n".join(out) + "</div>"
        body, count = re.subn(r"<p>&lt;!-- tabs --&gt;</p>(.*?)<p>&lt;!-- end tabs --&gt;</p>", group, body, flags=re.S)
        if "&lt;!-- tab" in body or "&lt;!-- end tabs" in body:
            raise SystemExit(f"{src}: a <!-- tabs -->, <!-- tab: -->, or <!-- end tabs --> line has no pair")
        return body

    @staticmethod
    def example_shots(body):
        """Puts each screenshot of an example (docs/site/shots/NAME-light.png
        of examples/NAME.tcl) in a window with a title bar, and gives it its
        dark shot for the dark color scheme."""
        def window(m):
            img, path, name = m.group(0), m.group(1), m.group(2)
            code = ROOT / "examples" / f"{name}.tcl"
            if not code.is_file():
                return img
            text = code.read_text(encoding="utf-8")
            # A title with a variable, as `wm title . "ttk widgets: $theme theme"`.
            def value(v):
                found = re.search(rf"\bset {v.group(1)} (\w+)", text)
                return found.group(1) if found else v.group(0)
            title = window_title(re.sub(r"\$(\w+)", value, text), name)
            dark = ""
            if (SHOTS / f"{name}-dark.png").is_file():
                dark = f'<source srcset="{path}{name}-dark.png" media="(prefers-color-scheme: dark)">'
            return f'<span class="ld-win ld-shot">{title_bar(title)}<picture>{dark}{img}</picture></span>'
        return re.sub(r'<img src="([^"]*assets/shots/)([a-z0-9-]+)-light\.png"[^>]*>', window, body)

    @staticmethod
    def app_figure(src, m, root):
        """`<!-- app: NAME; size: WxH -->` makes the still picture NAME-live
        of assets/shots, at W by H, a link to the page of the app of APPS
        that fills the window (app_page, #965), with a link under it."""
        name, w, h = m.group(1), m.group(2), m.group(3)
        if name not in APPS:
            raise SystemExit(f"{src}: no app {name} in APPS of tools/build-docs.py")
        app = APPS[name]
        alt = html.escape(app["alt"])
        href = root + app["page"]
        return (f'<figure class="app-link"><a href="{href}"><picture>'
                f'<source srcset="{root}assets/shots/{name}-live-dark.png" media="(prefers-color-scheme: dark)">'
                f'<img src="{root}assets/shots/{name}-live-light.png" width="{w}" height="{h}" alt="{alt}"></picture></a>'
                f'<figcaption><a href="{href}">{html.escape(app["link"])}</a></figcaption></figure>\n')

    @staticmethod
    def app_page(name):
        """The page of an app of APPS that fills the window (#965): the
        header of the site with the search field, a bar with a link back
        and the title, and the stage of assets/app.js,
        which shows the still picture until the first frame and keeps it
        in a window narrower than 760 CSS pixels. Gives the folder of the
        page and its HTML."""
        app = APPS[name]
        page = app["page"]
        root = rel(page, "")
        title = html.escape(app["title"])
        back, back_title = app["back"]
        alt = html.escape(app["alt"])
        return page, ('<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n'
                      '<meta name="viewport" content="width=device-width,initial-scale=1">\n'
                      f'<title>{title} · ztk</title>\n'
                      f'<meta name="description" content="{html.escape(app["description"], quote=True)}">\n'
                      f'<link rel="canonical" href="{html.escape(SITE + page, quote=True)}">\n'
                      f'<meta property="og:type" content="website"><meta property="og:site_name" content="beetlebug"><meta property="og:title" content="{title} · ztk">\n'
                      f'<meta property="og:description" content="{html.escape(app["description"], quote=True)}">\n'
                      f'<meta property="og:url" content="{html.escape(SITE + page, quote=True)}"><meta property="og:image" content="{SITE}assets/social.png">\n'
                      '<meta property="og:image:width" content="2400"><meta property="og:image:height" content="1260"><meta property="og:image:alt" content="ztk: Modern Tk for every screen."><meta name="twitter:card" content="summary_large_image">\n'
                      f'<link rel="icon" href="{root}assets/favicon.svg" type="image/svg+xml">\n'
                      f'<link rel="preload" href="{root}assets/kit/fonts/Inter-Regular-Latin1.woff2" as="font" type="font/woff2" crossorigin><link rel="preload" href="{root}assets/kit/fonts/Inter-Bold-Latin1.woff2" as="font" type="font/woff2" crossorigin><link rel="stylesheet" href="{root}assets/site.css">\n'
                      f'<script type="module" src="{root}assets/app.js"></script>\n'
                      '</head>\n<body class="app-body">\n'
                      '<header class="bb-top" data-current=""></header>\n'
                      f'<main class="app-page" data-app="{name}">\n'
                      f'<div class="ap-bar"><a href="{root}{back}">&larr; {html.escape(back_title)}</a><h1>{title}</h1></div>\n'
                      '<div class="ap-stage">'
                      f'<picture class="ap-still"><source srcset="{root}assets/shots/{name}-live-dark.png" media="(prefers-color-scheme: dark)">'
                      f'<img src="{root}assets/shots/{name}-live-light.png" alt="{alt}"></picture>'
                      '<p class="ap-note" role="status">The live app starts. It needs JavaScript and WebAssembly.</p></div>\n'
                      '</main>\n</body>\n</html>\n')

    @staticmethod
    def mascot_cards(root):
        """`<!-- mascot -->` makes the download cards of the mascot page: for
        each SVG of docs/site/mascot, the picture, a link to the SVG, and a
        PNG of a size that the reader selects (assets/mascot/mascot.js)."""
        cards = []
        for name, title in (("lamplighter", "The lamplighter"), ("lamplighter-badge", "The badge")):
            svg = f"{root}assets/mascot/{name}.svg"
            sizes = "".join(f'<option value="{n}"{" selected" if n == 512 else ""}>{n} px</option>'
                            for n in (16, 32, 48, 64, 128, 256, 512, 1024, 2048))
            cards.append(f'<figure class="mascot-card" data-svg="{svg}" data-name="{name}">'
                         f'<img src="{svg}" width="192" height="192" alt="{html.escape(title)}: a figure in a blue cloak and a dark hat, with a flame on a pole">'
                         f'<figcaption><strong>{html.escape(title)}</strong> '
                         f'<a href="{svg}" download>SVG</a> '
                         f'<label>PNG <select aria-label="The size of the PNG">{sizes}</select></label> '
                         f'<button type="button">Download PNG</button></figcaption></figure>')
        return (f'<div class="mascot-cards">{"".join(cards)}</div>'
                f'<script type="module" src="{root}assets/mascot/mascot.js"></script>\n')

    @staticmethod
    def more(src, body):
        """`<!-- more: TITLE -->` and `<!-- end more -->` lines make a folded
        section: the reader opens it with its title."""
        body, opened = re.subn(r"<p>&lt;!-- more: (.+?) --&gt;</p>", r'<details class="more"><summary>\1</summary>', body)
        body, closed = re.subn(r"<p>&lt;!-- end more --&gt;</p>", "</details>", body)
        if opened != closed:
            raise SystemExit(f"{src}: {opened} lines of <!-- more: --> and {closed} of <!-- end more -->")
        return body

    def live_blocks(self, src, tokens):
        """Marks each `tcl` block after a live marker, and drops the marker
        and an image paragraph of the same shot just before it."""
        out, i, count = [], 0, 0
        while i < len(tokens):
            t = tokens[i]
            m = MARK.match(tokens[i + 1].content.strip()) if t.type == "paragraph_open" and i + 1 < len(tokens) else None
            if not m:
                out.append(t)
                i += 1
                continue
            fence = tokens[i + 3] if i + 3 < len(tokens) else None
            if fence is None or fence.type != "fence" or fence.info.strip() != "tcl":
                raise SystemExit(f"{src}: a live marker is not just before a tcl block")
            name = m.group(2)
            title = re.search(r"; title: ([^;]+);", m.group(1))
            window = re.search(r"(?:^|; )window: ([^;]+?)\s*(?:;|$)", m.group(1))
            count += 1
            meta = {"live": True, "name": name, "id": f"live-{name}" if name else f"live-{count}", "alt": "",
                    "still": m.group(1).endswith("shot: update"), "title": title.group(1).strip() if title else None,
                    "window": window.group(1) if window else None,
                    "showcase": re.findall(r"\d+x\d+", m.group(1)) if m.group(1).startswith("showcase: ") else None}
            # `resize: MINxMIN-MAXxMAX`: the reader can resize the window
            # between the two sizes (assets/live.js).
            rs = re.search(r"(?:^|; )resize: (\d+x\d+-\d+x\d+)\s*(?:;|$)", m.group(1))
            meta["resize"] = rs.group(1) if rs else None
            if meta["title"] is None:
                heads = [k for k in range(len(out) - 1) if out[k].type == "heading_open"]
                meta["title"] = inline_text(out[heads[-1] + 1]) if heads else name
            if name:
                shot = f"widget-{name}-light.png"
                if len(out) >= 3 and out[-3].type == "paragraph_open" and out[-2].children and len(out[-2].children) == 1 \
                        and out[-2].children[0].type == "image" and out[-2].children[0].attrGet("src").endswith(shot):
                    meta["alt"] = inline_text(out[-2].children[0]) or out[-2].children[0].content
                    del out[-3:]
                meta["shot"] = (SHOTS / shot).is_file()
            fence.meta = meta
            out.append(fence)
            i += 4
        return out

    def link(self, src, page, href):
        if href.startswith(SITE):
            # A link to a URL of the site, as a README has it: a relative
            # link on the site. check_site_links checks its target.
            path, _, frag = href[len(SITE):].partition("#")
            self.site_links.append((src, path, frag))
            if path in PAGE_OF.values():
                return rel(page, path) + (f"#{frag}" if frag else "")
            return href
        if re.match(r"^[a-z][a-z0-9+.-]*:", href) or href.startswith("//"):
            return href
        if href.startswith("#"):
            self.links.append((src, page, href[1:]))
            return href
        path, _, frag = href.partition("#")
        target = posixpath.normpath(posixpath.join(posixpath.dirname(src), path))
        ref = re.fullmatch(r"docs/reference/([A-Za-z0-9_-]+)\.tcl", target)
        if ref and ref.group(1) != "_settings" and (ROOT / target).exists():
            # A widget of the reference (refdoc.tcl): its page.
            PAGE_OF[target] = f"reference/{ref.group(1)}/"
        if target in PAGE_OF:
            other = PAGE_OF[target]
            if frag:
                self.links.append((src, other, frag))
            return rel(page, other) + (f"#{frag}" if frag else "")
        if not (ROOT / target).exists():
            raise SystemExit(f"{src}: link to a missing file: {href}")
        kind = "tree" if (ROOT / target).is_dir() else "blob"
        return f"{REPO}/{kind}/main/{target}" + (f"#{frag}" if frag else "")

    @staticmethod
    def onpage(tokens, body):
        """A page of a platform section: the class `pf` for its spacing, and
        a list "On this page" of its h2 headings after the first paragraph,
        when it has four or more."""
        heads = [(tokens[i].attrGet("id"), inline_text(tokens[i + 1])) for i, t in enumerate(tokens)
                 if t.type == "heading_open" and t.tag == "h2"]
        if len(heads) >= 4:
            items = "".join(f'<li><a href="#{a}">{html.escape(text)}</a></li>' for a, text in heads)
            nav = f'<nav class="onpage" aria-label="On this page"><b>On this page</b><ul>{items}</ul></nav>\n'
            at = body.find("</p>")
            body = body[:at + 4] + "\n" + nav + body[at + 4:] if at >= 0 else nav + body
        return f'<div class="pf">{body}</div>'

    def figure(self, page, name, alt, caption):
        """A picture of a platform page in the light and the dark scheme,
        or an empty string when docs/site/shots has no file of NAME."""
        shots, root = SHOTS, rel(page, "") + "assets/shots/"
        light = next((f for f in (f"{name}-light.png", f"{name}.png") if (shots / f).is_file()), None)
        if light is None:
            return ""
        head = (shots / light).read_bytes()[:24]
        w, h = int.from_bytes(head[16:20], "big") // 2, int.from_bytes(head[20:24], "big") // 2
        dark = f"{name}-dark.png" if (shots / f"{name}-dark.png").is_file() else None
        source = f'<source srcset="{root}{dark}" media="(prefers-color-scheme: dark)">' if dark else ""
        tall = " tall" if h > w else ""
        return (f'<figure class="pfig{tall}"><picture>{source}<img src="{root}{light}" width="{w}" height="{h}" '
                f'alt="{html.escape(alt)}" loading="lazy"></picture>'
                f'<figcaption>{self.md.renderInline(caption)}</figcaption></figure>\n')

    @staticmethod
    def image(src, page, href):
        """Gives the URL of an image of a Markdown page. The build copies
        docs/site/shots to assets/shots, so the URL goes into assets/."""
        if re.match(r"^[a-z][a-z0-9+.-]*:", href) or href.startswith("//"):
            return href
        target = posixpath.normpath(posixpath.join(posixpath.dirname(src), href))
        if not target.startswith("docs/site/shots/") or not (SHOTS / target[len("docs/site/shots/"):]).is_file():
            raise SystemExit(f"{src}: the image is not a file in docs/site/shots: {href}")
        return rel(page, "") + "assets/" + target[len("docs/site/"):]

    @staticmethod
    def alerts(body):
        def replace(match):
            kind, rest = match.group(1).lower(), match.group(2)
            css = "alert warning" if kind in ("warning", "caution", "important") else "alert"
            return f'<div class="{css}"><p>{rest.strip()}</p></div>'
        return re.sub(r"<blockquote>\s*<p>\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*(.*?)</p>\s*</blockquote>", replace, body, flags=re.S)

    @staticmethod
    def toys():
        """The games of docs/toys/NAME.tcl, in the order of their header:
        dicts of name, title, widget, page, pitch, design, and code. The
        header is the first comment lines, `# key: value`."""
        games = []
        for f in sorted(TOY_DIR.glob("*.tcl")):
            code = f.read_text(encoding="utf-8")
            meta = dict(re.findall(r"^# ([a-z]+): (.+)$", code.split("\n\n", 1)[0], re.M))
            for key in ("title", "widget", "page", "pitch", "order"):
                if key not in meta:
                    raise SystemExit(f"{f}: the header has no line \"# {key}: ...\"")
            meta.update(name=f"toy-{f.stem}", code=code, design=f"docs/games/{f.stem}/README.md")
            games.append(meta)
        return sorted(games, key=lambda g: int(g["order"]))

    def toy_picker(self, page):
        """The Toys page: a button for each game, one frame, the code of each
        game in a hidden pre (assets/toys.js), and the notes of each game."""
        root = rel(page, "")
        games = self.toys()
        buttons, pres, notes = [], [], []
        for g in games:
            buttons.append(f'<button type="button" data-game="{g["name"]}" aria-pressed="false">'
                           f'<img src="{root}assets/shots/widget-{g["name"]}-dark.png" width="160" height="90" alt="">'
                           f'<span>{html.escape(g["title"])}</span></button>')
            pres.append(f'<pre hidden class="toy-game" data-name="{g["name"]}" data-slug="{slug(g["title"])}" data-title="{html.escape(g["title"], quote=True)}" '
                        f'data-shot="{root}assets/shots/widget-{g["name"]}">{html.escape(g["code"])}</pre>')
            other, design = PAGE_OF[g["page"]], PAGE_OF[g["design"]]
            hidden = "" if g is games[0] else " hidden"
            notes.append(f'<div class="toy-note" data-for="{g["name"]}"{hidden}>'
                         f'<p><b>{html.escape(g["title"])}</b>. {html.escape(g["pitch"])}</p>'
                         f'<p class="muted">The widget: <a href="{rel(page, other)}"><code>{html.escape(g["widget"])}</code></a>. '
                         f'<a href="{rel(page, design)}">Learn how {html.escape(g["title"])} works</a>.</p></div>')
        first = games[0]
        meta = {"live": True, "name": first["name"], "id": "live-toys", "alt": f"The title screen of {first['title']}", "still": True,
                "shot": (SHOTS / f"widget-{first['name']}-light.png").is_file()}
        return (f'<div class="toy-picker"><div class="toy-pick" role="group" aria-label="Pick a game">{"".join(buttons)}</div>'
                f'{self.live_figure(meta, first["code"], root)}{"".join(notes)}{"".join(pres)}</div>\n')

    def toy_card(self, page, name):
        """A card of a widget page: the shot, the name, and a link to the
        game on the Toys page."""
        root = rel(page, "")
        g = next((g for g in self.toys() if g["name"] == f"toy-{name}"), None)
        if g is None:
            raise SystemExit(f"{page}: no game docs/toys/{name}.tcl")
        toys = PAGE_OF["docs/toys.md"]
        return (f'<a class="toy-card" href="{rel(page, toys)}?game={slug(g["title"])}">'
                f'<picture><source srcset="{root}assets/shots/widget-{g["name"]}-dark.png" media="(prefers-color-scheme: dark)">'
                f'<img src="{root}assets/shots/widget-{g["name"]}-light.png" width="240" height="135" alt="" loading="lazy"></picture>'
                f'<span class="tc-text"><span class="tc-kicker">A game on this widget</span><b>{html.escape(g["title"])}</b>'
                f'<span>{html.escape(g["pitch"])}</span><span class="tc-go">Play {html.escape(g["title"])} &#8594;</span></span></a>\n')

    def toy_play(self, page, name):
        """One game in its frame, to play on the page of its tutorial."""
        g = next((g for g in self.toys() if g["name"] == f"toy-{name}"), None)
        if g is None:
            raise SystemExit(f"{page}: no game docs/toys/{name}.tcl")
        meta = {"live": True, "name": g["name"], "id": f"live-{g['name']}", "alt": f"The title screen of {g['title']}", "still": True,
                "shot": (SHOTS / f"widget-{g['name']}-light.png").is_file()}
        return self.live_figure(meta, g["code"], rel(page, ""))

    @staticmethod
    def live_figure(meta, code, root):
        """The HTML of a live snippet. assets/live.js turns the pre into an
        editor and the picture into the running window."""
        name = meta["name"]
        if meta.get("shot"):
            alt = html.escape(meta["alt"] or f"The widget {name}", quote=True)
            pic = (f'<picture><source srcset="{root}assets/shots/widget-{name}-dark.png" media="(prefers-color-scheme: dark)">'
                   f'<img src="{root}assets/shots/widget-{name}-light.png" width="360" height="240" alt="{alt}" loading="lazy"></picture>')
        else:
            pic = '<span class="ld-empty">The live window shows here.</span>'
        data = f' data-name="{html.escape(name)}"' if name else ""
        # A shot of a plain run ("shot: update") equals the first frame of the snippet.
        data += ' data-still="1"' if meta.get("still") and meta.get("shot") else ""
        code_html = f'<div class="ld-code"><pre><code class="language-tcl">{html.escape(code)}</code></pre></div>'
        if meta.get("showcase"):
            # A showcase: the app in the page itself, over the width of
            # the page and with no toolbar (assets/showcase.js). The size is
            # the logical size of the app, and the narrow size is for a
            # phone. The code is under a toggle.
            (w, h), (nw, nh) = [x.split("x") for x in meta["showcase"]]
            lines = code.count("\n")
            return (f'<figure class="showcase" data-size="{w}x{h}" data-narrow="{nw}x{nh}" style="--ar: {w} / {h}; --nar: {nw} / {nh}">'
                    f'<div class="sc-stage"><p class="sc-poster">The piece starts when it comes into view. It needs JavaScript and WebAssembly.</p></div>'
                    f'<details class="sc-code"><summary>The code: {lines} lines of Tcl</summary>{code_html}</details></figure>\n')
        if name and name.startswith("toy-"):
            # A game: a closed frame of 480 by 270 logical pixels
            # (assets/toys.js), and the code and the tools of the snippet
            # under a toggle.
            lines = code.count("\n")
            pic = pic.replace('width="360" height="240"', 'width="480" height="270"')
            return (f'<figure class="live-demo toy" id="{meta["id"]}"{data} data-size="480x270">'
                    f'<div class="ld-view"><div class="ld-frame">{pic}</div></div>'
                    f'<details class="ld-more"><summary>The code: {lines} lines of Tcl</summary>{code_html}'
                    f'<div class="ld-bar"><span class="ld-tag">Live</span></div></details>'
                    f'<div class="ld-err" role="status" hidden></div></figure>\n')
        # An example: a window with a title bar, the frame of the
        # canvas, and a border and a shadow of site.css.
        title = window_title(code, meta.get("window"), meta.get("title"), name)
        cls = "live-demo"
        if meta.get("resize"):
            # A window that the reader can resize sits above its code, with the width of the page.
            data += f' data-resize="{meta["resize"]}"'
            cls += " resizable"
        return (f'<figure class="{cls}" id="{meta["id"]}"{data}>'
                f'{code_html}'
                f'<div class="ld-view"><div class="ld-win">{title_bar(title)}<div class="ld-frame">{pic}</div></div></div>'
                f'{demo_bar(meta.get("resize"))}'
                f'<div class="ld-err" role="status" hidden></div></figure>\n')

    def nav(self, page):
        out, group, part = [], None, None
        # A page of the reference (refdoc.tcl) is in the group of reference/.
        home = "reference/" if page.startswith("reference/") or page in CMD_PAGES else page
        # The search page is in no group: the menu opens the group Start.
        active = next((section for _, other, section, _ in PAGES if other == home), PAGES[0][2])
        for _, other, section, label in PAGES:
            if other in CMD_PAGES:
                continue
            if section != group:
                if group in FOLDED or "/" in (group or ""):
                    out.append("</details>")
                head, _, sub = section.partition("/")
                if sub:
                    if head != part:
                        out.append(f"<h2>{html.escape(head)}</h2>")
                    state = " open" if section == active else ""
                    out.append(f'<details class="sub"{state}><summary>{html.escape(sub)}</summary>')
                elif section in FOLDED:
                    state = " open" if section == active else ""
                    out.append(f"<details{state}><summary>{html.escape(section)}</summary>")
                elif section != part:
                    out.append(f"<h2>{html.escape(section)}</h2>")
                group, part = section, head
            current = ' aria-current="page"' if other == page else ""
            game = step_of(other)
            if game and not page.startswith(game):
                # A step of a game tutorial shows only on the pages of its game.
                continue
            css = "item step" if game else "item"
            out.append(f'<a class="{css}" href="{rel(page, other)}"{current}>{html.escape(label)}</a>')
            if other == "reference/":
                # Each command of the reference, so that the rail keeps its
                # place on a reference page: the command of the page (or of
                # its subcommand) is the current entry (ztk#815).
                titles, last = dict(REF_AREAS), None
                tops = list(getattr(self, "ref_tops", []))
                have = {t for t, _ in tops}
                area_of = dict(self.ref_area_of)
                for name, area in REF_EXTRA_AREA.items():
                    # A command of docs/commands/ goes after the last
                    # command of its area, unless the reference has it.
                    if name in have:
                        continue
                    at = max((i for i, (_, t) in enumerate(tops) if area_of.get(t) == area), default=len(tops) - 1) + 1
                    tops.insert(at, (name, command_page(name)))
                    area_of[command_page(name)] = area
                # Each area in the order of REF_AREAS, and its commands by name.
                rank = {key: i for i, (key, _) in enumerate(REF_AREAS)}
                tops.sort(key=lambda e: (rank[area_of[e[1]]], e[0].lower()))
                for title, top in tops:
                    area = area_of[top]
                    if area != last:
                        # One folding group for each area, as on the index
                        # page. The group of the page is open.
                        if last is not None:
                            out.append("</details>")
                        here = any(area_of[t] == area and (t == page or page.startswith(t)) for _, t in tops)
                        out.append(f'<details class="cmd-area"{" open" if here else ""}><summary>{html.escape(titles[area])}</summary>')
                        last = area
                    mark = ' aria-current="page"' if top == page else ' aria-current="true"' if page.startswith(top) else ""
                    out.append(f'<a class="item cmd" href="{rel(page, top)}"{mark}>{html.escape(title)}</a>')
                # The platform names are in the part Platforms of the rail,
                # so "Platform commands" is one list with no heading for
                # each platform: each name has its prefix.
                if last is not None:
                    out.append("</details>")
                platform = sorted((e for _, items in ZTK_GROUPS[1:] for e in items), key=lambda e: e[0].lower())
                here = any(top == page or page.startswith(top) for _, top in platform)
                out.append(f'<details class="cmd-area"{" open" if here else ""}><summary>Platform commands</summary>')
                for title, top in platform:
                    mark = ' aria-current="page"' if top == page else ' aria-current="true"' if page.startswith(top) else ""
                    out.append(f'<a class="item cmd" href="{rel(page, top)}"{mark}>{html.escape(title)}</a>')
                out.append("</details>")
        if group in FOLDED or "/" in (group or ""):
            out.append("</details>")
        out.append("<h2>Source</h2>")
        out.append(f'<a class="item" href="{REPO}">GitHub</a>')
        out.append(f'<a class="item" href="{REPO}/releases">Releases</a>')
        return "\n".join(out)

    def ref_pager(self, page):
        """The previous and the next page of the reference, in the order
        of the rail (each command, then its subcommands), and the index."""
        seq = self.ref_seq
        i = next(n for n, (other, _) in enumerate(seq) if other == page)
        out = []
        if i > 0:
            other, label = seq[i - 1]
            out.append(f'<a class="prev" href="{rel(page, other)}"><span>Previous</span>{html.escape(label)}</a>')
        if i + 1 < len(seq):
            other, label = seq[i + 1]
            out.append(f'<a class="next" href="{rel(page, other)}"><span>Next</span>{html.escape(label)}</a>')
        out.append(f'<a class="up" href="{rel(page, "reference/")}"><span>Index</span>All commands</a>')
        return f'<nav class="pager" aria-label="Pages">{"".join(out)}</nav>'

    @staticmethod
    def pager(page):
        pages = [(other, label) for _, other, _, label in PAGES]
        i = next(n for n, (other, _) in enumerate(pages) if other == page)
        out = []
        if i > 0:
            other, label = pages[i - 1]
            out.append(f'<a class="prev" href="{rel(page, other)}"><span>Previous</span>{html.escape(label)}</a>')
        if i + 1 < len(pages):
            other, label = pages[i + 1]
            out.append(f'<a class="next" href="{rel(page, other)}"><span>Next</span>{html.escape(label)}</a>')
        return f'<nav class="pager" aria-label="Pages">{"".join(out)}</nav>'

    def document(self, page, title, body, meta=None):
        root = rel(page, "")
        meta = meta or {}
        name = f"{html.escape(title)} · {'Tk widget · ' if meta.get('head') else ''}ztk"
        script = f'\n<script type="module" src="{root}assets/live.js"></script>' if 'class="live-demo' in body else ""
        if 'class="showcase' in body:
            script += f'\n<script type="module" src="{root}assets/showcase.js"></script>'
        if 'class="tabs"' in body:
            script += f'\n<script type="module" src="{root}assets/tabs.js"></script>'
        if 'data-name="toy-' in body:
            script += f'\n<script type="module" src="{root}assets/toys.js"></script>'

        desc = html.escape(meta.get("description") or "A Tk replacement in Zig, on the ztcl interpreter, with a GPU renderer and CSS styles.", quote=True)
        return f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{name}</title><meta name="description" content="{desc}">
<link rel="canonical" href="{SITE}{page}">
<meta property="og:type" content="website"><meta property="og:site_name" content="beetlebug">
<meta property="og:title" content="{name}"><meta property="og:description" content="{desc}">
<meta property="og:url" content="{SITE}{page}"><meta property="og:image" content="{SITE}assets/social.png">
<meta property="og:image:width" content="2400"><meta property="og:image:height" content="1260">
<meta property="og:image:alt" content="ztk: Modern Tk for every screen."><meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="{root}assets/favicon.svg" type="image/svg+xml">
<link rel="preload" href="{root}assets/kit/fonts/Inter-Regular-Latin1.woff2" as="font" type="font/woff2" crossorigin><link rel="preload" href="{root}assets/kit/fonts/Inter-Bold-Latin1.woff2" as="font" type="font/woff2" crossorigin><link rel="stylesheet" href="{root}assets/site.css"><link rel="stylesheet" href="{root}assets/reference.css">{script}{meta.get("head", "")}</head>
<body><a class="skip" href="#content">Skip to the content</a>
{header(root, 'Reference' if page.startswith('reference/') else 'Docs')}
<div class="docs"><input class="toc-toggle" type="checkbox" id="toc"><label class="toc-button" for="toc">Contents</label>
<aside class="sidebar"><nav aria-label="Documentation">{self.nav(page)}</nav></aside>
<script>
// The menu keeps its scroll place and the open and closed state of each
// group from page to page, before the first paint. The group of the
// current entry is always open. The menu moves only when the current
// entry is outside its visible part.
(function () {{
  var s = document.currentScript.previousElementSibling, k = "nav-scroll", ko = "nav-open";
  if (!s) return;
  var ds = s.querySelectorAll("details"), open = {{}};
  try {{ open = JSON.parse(sessionStorage.getItem(ko) || "{{}}"); }} catch (e) {{}}
  ds.forEach(function (d) {{
    var n = d.querySelector("summary").textContent;
    if (n in open && !d.querySelector("a[aria-current]")) d.open = open[n];
    d.addEventListener("toggle", function () {{
      open[n] = d.open;
      try {{ sessionStorage.setItem(ko, JSON.stringify(open)); }} catch (e) {{}}
    }});
  }});
  if (s.offsetParent === null) return;
  try {{ var v = sessionStorage.getItem(k); if (v !== null) s.scrollTop = +v; }} catch (e) {{}}
  var c = s.querySelector("a[aria-current]");
  if (c) {{
    var cr = c.getBoundingClientRect(), sr = s.getBoundingClientRect(), pad = 48;
    if (cr.top < sr.top + pad) s.scrollTop -= sr.top + pad - cr.top;
    else if (cr.bottom > sr.bottom - pad) s.scrollTop += cr.bottom - (sr.bottom - pad);
  }}
  addEventListener("pagehide", function () {{ try {{ sessionStorage.setItem(k, s.scrollTop); }} catch (e) {{}} }});
}})();
</script>
<main class="prose" id="content">{body}{self.pager(page) if any(p == page for _, p, _, _ in PAGES) else self.ref_pager(page) if page in self.ref_index_of else ""}</main></div>
<footer class="foot docs-foot"><div class="wrap"><span>ztk · Code <a href="https://github.com/beetlebugorg/ztk/blob/main/LICENSE">BSD-2-Clause</a> · Docs <a href="https://github.com/beetlebugorg/ztk/blob/main/LICENSE-docs">CC BY-NC-SA 4.0</a></span><span>AI agents write the code, the tests, and the docs of this project, on purpose. <a href="{root}#ai-driven">Why</a></span><span class="right"><a href="{root}">Home</a><a href="https://beetlebug.org/ztcl/">ztcl</a><a href="{REPO}">Source on GitHub</a></span></div></footer>
</body></html>
"""

    def check_landing(self, text):
        for src in re.findall(r'(?:src|srcset)="([^"]+)"', text):
            if not src.startswith("assets/shots/") or not (SHOTS / src[len("assets/shots/"):]).is_file():
                raise SystemExit(f"docs/site/index.html: the image is not a file in docs/site/shots: {src}")
        for href in re.findall(r'href="([^"]+)"', text):
            if re.match(r"^[a-z][a-z0-9+.-]*:", href) or href.startswith("//"):
                continue
            path, _, frag = href.partition("#")
            if path.startswith("play/"):
                # The web build of --live. A build with no --live has no play/ folder.
                if self.live is not None and not (self.live / path[len("play/"):]).exists():
                    raise SystemExit(f"docs/site/index.html: link to a missing file: {href}")
                continue
            if path in ("llms.txt", "llms-full.txt", "api.json"):
                # The files for agents (agents()).
                continue
            if path.startswith("assets/"):
                if not (SITE_DIR / path[len("assets/"):]).exists():
                    raise SystemExit(f"docs/site/index.html: link to a missing file: {href}")
                continue
            page = posixpath.normpath(path or ".").lstrip("./")
            page = "" if page in ("", ".") else page.rstrip("/") + "/"
            if page != "" and page not in self.anchors:
                raise SystemExit(f"docs/site/index.html: link to a missing page: {href}")
            ids = set(re.findall(r'id="([^"]+)"', text)) if page == "" else self.anchors[page]
            if frag and frag not in ids:
                raise SystemExit(f"docs/site/index.html: link to a missing anchor: {href}")

    @staticmethod
    def agents(out, refs):
        """The files for agents (https://llmstxt.org): llms.txt lists the
        pages, llms-full.txt has the Markdown of each page, and api.json
        is the API index of tools/api-index.tcl."""
        intro = ("# ztk\n\n> Tk rebuilt in Zig on the ztcl interpreter. A script uses the Tk 8.6 commands, "
                 "and ztk draws it with CSS styles: on Wayland, on Windows with Direct3D 12, and in a browser with WebGPU or WebGL 2. "
                 "An agent can see and drive the window it builds: ztk::snapshot gives a PNG of a widget, "
                 "ztk::tree gives each widget with its class and its box, and ztk::inject sends pointer and key "
                 "events. `ztk --headless` runs a script with no display.\n\n")
        lines, full, group = [intro], [intro], None
        for src, page, section, label in PAGES:
            if section == "References":
                continue
            if section != group:
                lines.append(f"\n## {section.replace('/', ': ')}\n\n")
                group = section
            lines.append(f"- [{label}]({SITE}{page})\n")
            full.append(f"\n\n<!-- {SITE}{page} -->\n\n" + (ROOT / src).read_text(encoding="utf-8"))
        lines.append("\n## Command reference: each command\n\n")
        lines.extend(f"- [{title}]({SITE}{page})\n" for title, page in sorted(refs, key=lambda r: r[0].lower()))
        lines.append(f"\n## For agents\n\n- [API index]({SITE}api.json): each command, and each widget command with its options and their defaults, from the build of the site.\n"
                     f"- [Full text]({SITE}llms-full.txt): the Markdown of each page above.\n")
        (out / "llms.txt").write_text("".join(lines), encoding="utf-8")
        (out / "llms-full.txt").write_text("".join(full), encoding="utf-8")
        shutil.copy(SITE_DIR / "api.json", out / "api.json")

    def ref_link(self, target, page):
        """The href of a link target of a Tcl entry (refdoc.tcl pages)."""
        if re.match(r"^[a-z][a-z0-9+.-]*:", target) and not target.startswith("cmd:"):
            return target
        path, _, frag = target.partition("#")
        if path.startswith("cmd:"):
            name = path[4:]
            other = self.ref_pages.get(name) or COMMAND_PAGES.get(name) or COMMAND_PAGES.get(name.split()[0])
            if other is None:
                raise SystemExit(f"{page}: a link to a command with no page: {name}")
        else:
            other = path
            if other not in PAGE_OF.values() and other not in self.anchors:
                raise SystemExit(f"{page}: a link to a missing page: {target}")
        if frag:
            self.links.append((page, other, frag))
        return rel(page, other) + (f"#{frag}" if frag else "")

    def check_readmes(self):
        """Checks the links of each README.md outside docs/ that GitHub
        shows. A link to the Markdown file of a page of the site is an
        error: the link must be the URL of the page. A link to a URL of
        the site goes to check_site_links."""
        names = subprocess.run(["git", "ls-files", "--", "README.md", "*/README.md"], cwd=ROOT,
                               capture_output=True, text=True, check=True).stdout.split()
        bad = []
        for src in names:
            if src.startswith("docs/"):
                continue
            for token in self.md.parse((ROOT / src).read_text(encoding="utf-8")):
                for child in token.children or []:
                    if child.type != "link_open":
                        continue
                    href = child.attrGet("href")
                    if href.startswith(SITE):
                        self.site_links.append((src, *href[len(SITE):].partition("#")[::2]))
                        continue
                    if re.match(r"^[a-z][a-z0-9+.-]*:", href) or href.startswith(("#", "//")):
                        continue
                    path, _, frag = href.partition("#")
                    target = posixpath.normpath(posixpath.join(posixpath.dirname(src), path))
                    if target in PAGE_OF:
                        bad.append(f"{src}: {href} is a page of the site: link to {SITE}{PAGE_OF[target]}{'#' + frag if frag else ''}")
        if bad:
            raise SystemExit("README links to Markdown pages:\n" + "\n".join(bad))

    @staticmethod
    def play_icon(out):
        """Gives the pages of the web build (play/) the icon of the site,
        assets/favicon.svg. The web build alone has no icon file, so its
        pages name none."""
        for path in (out / "play").rglob("*.html"):
            text = path.read_text(encoding="utf-8")
            if "</head>" not in text or 'rel="icon"' in text:
                continue
            up = os.path.relpath(out, path.parent).replace(os.sep, "/")
            icon = f'<link rel="icon" href="{up}/assets/favicon.svg" type="image/svg+xml">\n'
            path.write_text(text.replace("</head>", icon + "</head>", 1), encoding="utf-8")

    @staticmethod
    def theme(out, live=False):
        """Puts the site kit into each page with a head: the script of the
        head before the first paint (THEME_HEAD), assets/kit/bb.css before
        the CSS of the page (whose color tokens win), and assets/kit/bb.js,
        which runs the theme button and the menu. It also puts the header
        into a page with <header class="bb-top" data-current="NAME">."""
        for path in out.rglob("*.html"):
            text = path.read_text(encoding="utf-8")
            if "</head>" not in text or "assets/kit/bb.js" in text:
                continue
            up = os.path.relpath(out, path.parent).replace(os.sep, "/")
            root = "" if up == "." else up + "/"
            head = (THEME_HEAD + f'<link rel="stylesheet" href="{root}assets/kit/bb.css">'
                    f'<script src="{root}assets/kit/bb.js" defer></script>\n')
            if 'class="bb-top"' in text:
                head += (f'<link rel="stylesheet" href="{root}assets/panel.css">'
                         f'<meta name="fm-search-ext" content=\'{MAKE_EXT}\'>'
                         f'<script type="module" src="{root}assets/panel.js"></script>\n'
                         f'<link rel="stylesheet" href="{root}assets/t2u/make.css">'
                         f'<script type="module" src="{root}assets/t2u/live.js"></script>\n')
                # With the web build, the panel runs in play/ztk.wasm and
                # draws live widgets (ztk#1404).
                if live:
                    head += f'<meta name="fm-ztk" content="{root}play/">\n'
            m = re.search(r'<link rel="stylesheet"|<style|</head>', text)
            text = text[:m.start()] + head + text[m.start():]
            text = re.sub(r'<header class="bb-top" data-current="([^"]*)"></header>',
                          lambda m: header(root, m.group(1)), text)
            path.write_text(text, encoding="utf-8")

    def check_site_links(self, out):
        """Checks each link to a URL of the site against the output folder:
        a page with its anchor, or a file."""
        bad = []
        for src, path, frag in self.site_links:
            path = path.partition("?")[0]
            if path.startswith("play/") and self.live is None:
                # The web build of --live. A build with no --live has no play/ folder.
                continue
            target = out / path
            if path == "" or path.endswith("/"):
                target = target / "index.html"
            if not target.is_file():
                bad.append(f"{src}: link to a missing page: {SITE}{path}")
            elif 'http-equiv="refresh"' in (text := target.read_text(encoding="utf-8", errors="replace")):
                bad.append(f"{src}: link to a redirect: {SITE}{path}")
            elif frag and f'id="{frag}"' not in text:
                bad.append(f"{src}: link to a missing anchor: {SITE}{path}#{frag}")
        if bad:
            raise SystemExit("links to the site:\n" + "\n".join(bad))

    @staticmethod
    def check_capabilities():
        """Checks that the rows "On" of the table of capabilities in
        SECURITY.md are the capabilities that the ztk program turns on
        with no flag (allow_bits in src/main.zig)."""
        main = (ROOT / "src" / "main.zig").read_text(encoding="utf-8")
        line = re.search(r"^ *var allow_bits: u32 = (.*);$", main, re.M)
        if line is None:
            raise SystemExit("src/main.zig: no line `var allow_bits: u32 = ...;`")
        names = set(re.findall(r"Capability\.(\w+)", line.group(1)))
        text = (ROOT / "SECURITY.md").read_text(encoding="utf-8")
        table = re.search(r"^\| Capability \| What it adds \| Default in `ztk` \|\n((?:\|.*\n)+)", text, re.M)
        if table is None:
            raise SystemExit("SECURITY.md: no table with the header | Capability | What it adds | Default in `ztk` |")
        rows = set(re.findall(r"^\| `(\w+)` \|.*\| On \|$", table.group(1), re.M))
        if rows != names:
            raise SystemExit(f"SECURITY.md: the capabilities that are on differ from allow_bits of src/main.zig: "
                             f"missing {sorted(names - rows)}, extra {sorted(rows - names)}")

    @staticmethod
    def sitemap(out, pages):
        """sitemap.xml: the URL of each page."""
        urls = "".join(f"<url><loc>{html.escape(SITE + p)}</loc></url>\n" for p in pages)
        (out / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n'
                                         '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
                                         f"{urls}</urlset>\n", encoding="utf-8")

    @staticmethod
    def check_pages(out):
        """Checks each page of the output folder for search engines: a
        title, a meta description, one h1, a canonical link to its own
        URL, and a line in sitemap.xml. A redirect page has none of them
        and is not in the sitemap. The pages of play/ are the web build."""
        listed = set(re.findall(r"<loc>([^<]+)</loc>", (out / "sitemap.xml").read_text(encoding="utf-8")))
        bad, count = [], 0
        for path in sorted(out.rglob("index.html")):
            folder = path.parent.relative_to(out).as_posix()
            if folder == "play" or folder.startswith("play/"):
                continue
            text = path.read_text(encoding="utf-8")
            url = SITE + ("" if folder == "." else folder + "/")
            if 'http-equiv="refresh"' in text:
                if url in listed:
                    bad.append(f"{url}: a redirect in the sitemap")
                continue
            count += 1
            title = re.search(r"<title>([^<]+)</title>", text)
            desc = re.search(r'<meta name="description" content="([^"]+)"', text)
            canon = re.search(r'<link rel="canonical" href="([^"]+)"', text)
            h1 = len(re.findall(r"<h1[ >]", text))
            for ok, what in ((title, "no title"), (desc, "no meta description"), (h1 == 1, f"{h1} h1 elements"),
                             (canon and html.unescape(canon.group(1)) == url, "no canonical link to its URL"), (url in listed, "not in sitemap.xml")):
                if not ok:
                    bad.append(f"{url}: {what}")
        if bad:
            raise SystemExit("the pages for search engines:\n" + "\n".join(bad))
        return count

    @staticmethod
    def ref_index(rendered, pages):
        """Adds the list of the commands to the index page reference/, in
        the areas of REF_AREAS with the summary of each, and a filter
        field. Then links each guide page of REF_GUIDES to the reference
        pages of its commands, under its title, and each of those pages
        back to its guide page."""
        tops = [p for p in pages if re.fullmatch(r"reference/[^/]+/", p["page"])]
        sections = []
        order = ref_order(tops)
        summary = command_summaries()

        def row(name, page, text):
            return (f'<li data-name="{html.escape(name.lower())}"><a href="{rel("reference/", page)}"><code>{html.escape(name)}</code></a> '
                    f'{html.escape(text)}</li>')
        for key, label in REF_AREAS:
            items = [p for area, p in order if area == key]
            have = {p["title"] for p in items}
            extra = [n for n, a in REF_EXTRA_AREA.items() if a == key and n not in have]
            if not items and not extra:
                continue
            entries = [(p["title"], p["page"], p["description"]) for p in items] + [(n, command_page(n), summary.get(n, "")) for n in extra]
            rows = "".join(row(*e) for e in sorted(entries, key=lambda e: e[0].lower()))
            sections.append(f'<section class="ref-area"><h2 id="{key}">{html.escape(label)}</h2><ul class="ref-list">{rows}</ul></section>')
        for key, head, groups in (("platform", "Platform commands", ZTK_GROUPS[1:]),):
            rows = "".join(row(t, pg, summary.get(t, "")) for t, pg in sorted((e for _, items in groups for e in items), key=lambda e: e[0].lower()))
            sections.append(f'<section class="ref-area"><h2 id="{key}">{html.escape(head)}</h2><ul class="ref-list">{rows}</ul></section>')
        # The field of the index is a field of the search panel of Flight
        # Manual with the filter command: (data-fm-filter): the same
        # engine, and it hides the rows of the list that are not results.
        index = ('<form class="search fm-search fm-local" role="search" action="../search/" method="get"><label class="visually-hidden" for="ref-q">Find a command</label><input id="ref-q" type="search" name="q" placeholder="Find a command: grid, ttk::entry, wm" autocomplete="off" spellcheck="false" data-fm-pills="command:" data-fm-filter=".ref-list li" data-fm-group=".ref-area" data-fm-none=".ref-none"></form><p class="ref-none" hidden>No command matches.</p>' + "".join(sections))
        page_of = {p["title"]: p["page"] for p in tops}
        for guide, names in REF_GUIDES.items():
            for name in names:
                if name not in page_of:
                    raise SystemExit(f"REF_GUIDES: {guide}: no page of docs/reference/ for {name}")
        guide_of = {page_of[n]: guide for guide, names in REF_GUIDES.items() for n in names}
        titles = {page: title for page, title, _ in rendered}
        out = []
        for page, title, body in rendered:
            if page == "reference/":
                body += index
            elif page in REF_GUIDES:
                links = ", ".join(f'<a href="{rel(page, page_of[n])}"><code>{html.escape(n)}</code></a>' for n in REF_GUIDES[page])
                body = put_after_h1(body, f'<p class="ref-links">Command reference: {links}</p>')
            elif page in guide_of:
                guide = guide_of[page]
                body = put_after_h1(body, f'<p class="ref-links">Guide: <a href="{rel(page, guide)}">{html.escape(titles[guide])}</a></p>')
            out.append((page, title, body))
        return out

    def bundle_apps(self, out):
        """Bundles each app of APPS with the ztk.wasm of the live build
        (`ztk bundle --target wasm`) into apps/NAME/, with its style sheet
        as apps/NAME/app.css (#923). The app uses the fonts of play/, so
        the folder of fonts that the bundle writes goes away."""
        exe = next((ROOT / "zig-out" / "bin" / n for n in ("ztk", "ztk.exe") if (ROOT / "zig-out" / "bin" / n).exists()), None)
        if exe is None:
            raise SystemExit("zig-out/bin/ztk is missing: run `zig build` first")
        for name, app in APPS.items():
            src = ROOT / app["dir"]
            dest = out / "apps" / name
            dest.mkdir(parents=True)
            r = subprocess.run([str(exe), "bundle", "--target", "wasm", "--runner", str(self.live / "ztk.wasm"),
                                "-o", str(dest / f"{name}.wasm"), *app["files"]], cwd=src, capture_output=True, timeout=600)
            if r.returncode != 0:
                raise SystemExit(f"ztk bundle of the app {name}: {r.stderr.decode('utf-8', 'replace').strip()}")
            shutil.rmtree(dest / "fonts", ignore_errors=True)
            shutil.copy(src / app["css"], dest / "app.css")
            print(f"bundled the app {name}: {(dest / f'{name}.wasm').stat().st_size} bytes")

    @staticmethod
    def refdoc_pages():
        """The pages of the Tcl entries of the reference: the JSON of
        `refdoc.tcl pages`, which runs on the ztk program of zig-out/bin."""
        exe = next((ROOT / "zig-out" / "bin" / n for n in ("ztk", "ztk.exe") if (ROOT / "zig-out" / "bin" / n).exists()), None)
        if exe is None:
            raise SystemExit("zig-out/bin/ztk is missing: run `zig build` first")
        fd, path = tempfile.mkstemp(suffix=".json")
        os.close(fd)
        try:
            r = subprocess.run([str(exe), "--headless", "--allow", "interp,exec", (ROOT / "tools" / "refdoc.tcl").as_posix(), "pages", path],
                               capture_output=True, timeout=600, cwd=ROOT)
            if r.returncode != 0:
                raise SystemExit(f"tools/refdoc.tcl pages: {r.stdout.decode('utf-8', 'replace')}{r.stderr.decode('utf-8', 'replace')}")
            return json.loads(Path(path).read_text(encoding="utf-8"))
        finally:
            os.unlink(path)

    def refdoc_looks(self):
        """The pictures of the widget reference (`look` in docs/reference):
        tools/refdoc.tcl lists them, and tools/ref-looks.tcl draws each with
        ztk::snapshot, at a scale of 2, light and dark, in a temporary
        folder. Gives the folder."""
        exe = next(ROOT / "zig-out" / "bin" / n for n in ("ztk", "ztk.exe") if (ROOT / "zig-out" / "bin" / n).exists())
        folder = Path(tempfile.mkdtemp(prefix="ztk-looks-"))
        listing = folder / "looks.txt"
        steps = [[str(exe), "--headless", "--allow", "interp,exec", (ROOT / "tools" / "refdoc.tcl").as_posix(), "looks", (listing).as_posix()]]
        for scheme in ("light", "dark"):
            steps.append([str(exe), "--headless", "--scale", "2", *(["--dark"] if scheme == "dark" else []),
                          "--allow", "file,channels,event", str(ROOT / "tools" / "ref-looks.tcl"), str(listing), str(folder / "png"), scheme])
        for cmd in steps:
            r = subprocess.run(cmd, capture_output=True, timeout=600, cwd=ROOT)
            if r.returncode != 0:
                raise SystemExit(f"{' '.join(cmd[-4:])}: {r.stdout.decode('utf-8', 'replace')}{r.stderr.decode('utf-8', 'replace')}")
        return folder / "png"

    def sheets(self):
        """The contact sheets (ztk#828): tools/sheets.tcl draws one picture
        for each cell, light and dark, from the values of the code. The
        cursor names come from the map of src/platform/platform.zig. Gives
        the folder of the pictures and the cells, by sheet."""
        exe = next(ROOT / "zig-out" / "bin" / n for n in ("ztk", "ztk.exe") if (ROOT / "zig-out" / "bin" / n).exists())
        folder = Path(tempfile.mkdtemp(prefix="ztk-sheets-"))
        src = (ROOT / "src" / "platform" / "platform.zig").read_text(encoding="utf-8")
        start = src.index("pub const Cursor = enum {")
        shapes = re.findall(r"^\s+([a-z_]+),\s*$", src[start:src.index("pub fn", start)], re.M)
        tk = src.index("pub fn fromTk", start)
        names = re.findall(r'\.\{ "([^"]+)", \.([a-z_]+) \}', src[tk:src.index("return null", tk)])
        if not shapes or not names:
            raise SystemExit("tools/build-docs.py: no cursor shapes or names in src/platform/platform.zig")
        (folder / "cursors.txt").write_text("".join(f"* {x}\n" for x in shapes) + "".join(f"{n} {x}\n" for n, x in names), encoding="utf-8")
        for scheme in ("light", "dark"):
            cmd = [str(exe), "--headless", "--scale", "2", *(["--dark"] if scheme == "dark" else []), "--allow", "file,channels",
                   (ROOT / "tools" / "sheets.tcl").as_posix(), (folder / "cursors.txt").as_posix(), (folder / "png").as_posix(), scheme]
            r = subprocess.run(cmd, capture_output=True, timeout=600, cwd=ROOT)
            if r.returncode != 0:
                raise SystemExit(f"tools/sheets.tcl {scheme}: {r.stdout.decode('utf-8', 'replace')}{r.stderr.decode('utf-8', 'replace')}")
        cells = {}
        for line in (folder / "png" / "cells.txt").read_text(encoding="utf-8").splitlines():
            sheet, cell, group, note, labels = line.split("\t")
            cells.setdefault(sheet, []).append({"cell": cell, "group": group, "note": note, "names": [x for x in labels.split("|") if x]})
        return folder / "png", cells

    def sheet_fill(self, body, page):
        """The grid of a `<!-- sheet: NAME -->` line, and the notes of its
        `<!-- same: A B: TEXT -->` lines. Two cells of one group with the
        same pixels, light and dark, fail the build unless a note names
        both (ztk#828)."""
        m = re.search(r'<div data-sheet="([a-z]+)"></div>\n?', body)
        if not m:
            return body
        name = m.group(1)
        if name not in self.sheet_cells:
            raise SystemExit(f"{page}: no sheet {name} in tools/sheets.tcl")
        same = re.findall(r'<div data-same="([a-z0-9_-]+) ([a-z0-9_-]+)">(.+?)</div>', body)
        allowed = {frozenset((a, b)) for a, b, _ in same}
        root = rel(page, "") + "assets/sheets/"
        cells = self.sheet_cells[name]
        seen, bad = {}, []
        for c in cells:
            key = (c["group"], *((self.sheet_dir / name / f"{c['cell']}-{s}.png").read_bytes() for s in ("light", "dark")))
            if key in seen and frozenset((seen[key], c["cell"])) not in allowed:
                bad.append(f"{seen[key]} and {c['cell']}")
            seen.setdefault(key, c["cell"])
        if bad:
            raise SystemExit(f"sheet {name}: cells with the same pixels and no note that says why: " + ", ".join(bad))
        rows = []
        for group in dict.fromkeys(c["group"] for c in cells):
            out = []
            for c in (c for c in cells if c["group"] == group):
                w, h = self.png_size(self.sheet_dir / name / f"{c['cell']}-light.png")
                file = f"{root}{name}/{c['cell']}"
                css = f' style="cursor: {html.escape(c["note"][4:])}"' if name == "cursors" else ""
                labels = "".join(f"<code>{html.escape(n)}</code>" for n in c["names"]) or "<code>(CSS only)</code>"
                note = f"<small>{html.escape(c['note'])}</small>" if c["note"] else ""
                out.append(f'<span class="ref-look-cell sheet-cell"{css}><picture><source srcset="{html.escape(file)}-dark.png" media="(prefers-color-scheme: dark)">'
                           f'<img src="{html.escape(file)}-light.png" width="{w // 2}" height="{h // 2}" loading="lazy" alt="{html.escape(" ".join(c["names"]) or c["note"])}"></picture>{labels}{note}</span>')
            rows.append(f'<div class="ref-look-row">{"".join(out)}</div>')
        notes = "".join(f"<li>{t}</li>" for _, _, t in same)
        grid = f'<figure class="ref-look sheet">{"".join(rows)}</figure>' + (f'<ul class="sheet-notes">{notes}</ul>' if notes else "")
        body = re.sub(r'<div data-same="[^"]*">.+?</div>\n?', "", body)
        return body.replace(m.group(0), grid)

    def why_values(self):
        """The numbers, the outputs, and the pictures of docs/why-ztk.md,
        made at each build so the page cannot go out of date:
        docs/why/measure.tcl in ztk --headless, plus the start time and a
        compare of two runs measured here. A release build in
        zig-out/release is used when it exists (the docs workflow makes
        one); the page names the build. Gives the values and the folder of
        the pictures."""
        bins = [ROOT / "zig-out" / "release" / "bin", ROOT / "zig-out" / "bin"]
        exe = next((d / n for d in bins for n in ("ztk", "ztk.exe") if (d / n).exists()), None)
        if exe is None:
            raise SystemExit("zig-out/bin/ztk is missing: run `zig build` first")
        folder = Path(tempfile.mkdtemp(prefix="ztk-why-"))
        r = subprocess.run([str(exe), "--headless", "--scale", "2", "--allow", "file,channels",
                            (ROOT / "docs" / "why" / "measure.tcl").as_posix(), folder.as_posix()], capture_output=True, timeout=600, cwd=ROOT)
        if r.returncode != 0:
            raise SystemExit(f"docs/why/measure.tcl: {r.stdout.decode('utf-8', 'replace')}{r.stderr.decode('utf-8', 'replace')}")
        values = {}
        for line in (folder / "values.tsv").read_text(encoding="utf-8").splitlines():
            name, _, v = line.partition("\t")
            values[name] = re.sub(r"\\(.)", lambda m: "\n" if m.group(1) == "n" else m.group(1), v)
        version = subprocess.run([str(exe), "--version"], capture_output=True, timeout=60).stdout.decode("utf-8", "replace").split()
        mode = {"fast": "ReleaseFast", "safe": "ReleaseSafe", "small": "ReleaseSmall", "debug": "Debug"}.get(version[-1], version[-1]) if version else "?"
        values["build"] = f"{mode}, {version[3] if len(version) > 3 else '?'}"
        # The start time: a process that starts, draws the form, writes
        # its picture, and ends. The median of 7 runs.
        times, pictures = [], []
        for k in range(7):
            shot = folder / f"start{k}.png"
            t0 = time.perf_counter()
            subprocess.run([str(exe), "--headless", "--scale", "2", "--exit-after-frames", "1", "--screenshot", str(shot),
                            (ROOT / "docs" / "why" / "form.tcl").as_posix()], capture_output=True, timeout=60, cwd=ROOT)
            times.append(time.perf_counter() - t0)
            pictures.append(hashlib.sha256(shot.read_bytes()).hexdigest() if shot.is_file() else "")
        values["start_ms"] = f"{sorted(times)[len(times) // 2] * 1000:.0f}"
        values["same_pixels"] = "yes" if pictures[0] and len(set(pictures)) == 1 else "no"
        values["runs"] = str(len(pictures))
        values["sha"] = pictures[0][:16]
        return values, folder

    def why_fill(self, body, page):
        """Each {{why.NAME}} of a page as its value, and each why:NAME.png
        image as the picture in assets/why/."""
        if "{{why." not in body and '"why:' not in body:
            return body
        def value(m):
            if m.group(1) not in self.why:
                raise SystemExit(f"{page}: no value why.{m.group(1)} from docs/why/measure.tcl")
            return html.escape(self.why[m.group(1)])
        body = re.sub(r"\{\{why\.([a-z_]+)\}\}", value, body)
        root = rel(page, "") + "assets/why/"
        def img(m):
            path = self.why_dir / m.group(1)
            if not path.is_file():
                raise SystemExit(f"{page}: no picture {m.group(1)} from docs/why/measure.tcl")
            w, h = self.png_size(path)
            return f'<img src="{html.escape(root + m.group(1))}" width="{w // 2}" height="{h // 2}" '
        return re.sub(r'<img src="why:([a-z0-9-]+\.png)" ', img, body)

    def poster_sizes(self, text):
        """Gives each picture of assets/shots on the landing page the shape
        of its file: the width of the page stays, and the height follows
        the file. The pictures are made at each build, so a height by hand
        goes stale when a window grows, and until the picture comes the
        browser lays out its box with the stale shape. A live card that
        took its size then had the wrong shape (the gallery in dark at
        ratio 2 and 3, in a check of ztk#859)."""
        def fix(m):
            pw, ph = self.png_size(SHOTS / m.group(2))
            w = int(m.group(3))
            return f'{m.group(1)} width="{w}" height="{round(w * ph / pw)}"'
        return re.sub(r'(<img src="assets/shots/([a-z0-9-]+\.png)"[^>]*?) width="(\d+)" height="(\d+)"', fix, text)

    @staticmethod
    def png_size(path):
        """The width and the height of a PNG file, from its IHDR chunk."""
        head = path.read_bytes()[:24]
        return int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")

    def look_twins(self, pages):
        """The values of one option, or the states, whose pictures on a
        reference page have the same pixels, light and dark: a list of
        (page, labels, note). A row of pictures with twins must say why
        in its note (`-note` of `look`), or the build fails (ztk#821)."""
        out = []
        for p in pages:
            for fig in re.findall(r'<figure class="ref-look">(.*?)</figure>', p["body"], re.S):
                cells = re.findall(r'<img src="refdoc-look:([^"]*)-light\.png".*?</picture><code>([^<]*)</code>', fig, re.S)
                cap = re.search(r"<figcaption>(.*?)</figcaption>", fig, re.S)
                note = re.sub(r"^Each with <code>.*?</code>\.\s*", "", cap.group(1), flags=re.S).strip() if cap else ""
                seen = {}
                for name, label in cells:
                    key = tuple((self.looks / f"{name}-{scheme}.png").read_bytes() for scheme in ("light", "dark"))
                    seen.setdefault(key, []).append(html.unescape(label))
                out.extend((p["page"], labels, note) for labels in seen.values() if len(labels) > 1)
        return out

    def look_links(self, body, page):
        """Each refdoc-look: link of a reference page as the path of its
        picture, and each <img> of a look with its width and height in
        CSS pixels (half the pixels of the picture), so the page keeps its
        size while the pictures load."""
        root = rel(page, "") + "assets/looks/"
        def img(m):
            name = html.unescape(m.group(1))
            path = self.looks / name
            if not path.is_file() or not path.with_name(path.name.replace("-light.png", "-dark.png")).is_file():
                raise SystemExit(f"reference {page}: no picture {name}")
            w, h = self.png_size(path)
            return f'<img src="{html.escape(root + name)}" width="{w // 2}" height="{h // 2}" loading="lazy" '
        body = re.sub(r'<img src="refdoc-look:([^"]*)" ', img, body)
        return body.replace('srcset="refdoc-look:', f'srcset="{html.escape(root)}')

    def run(self, out):
        self.check_capabilities()
        self.check_readmes()
        rendered = [(page, *self.render(src, page)) for src, page, _, _ in PAGES]
        self.why, self.why_dir = self.why_values()
        rendered = [(page, title, self.why_fill(body, page)) for page, title, body in rendered]
        self.sheet_dir, self.sheet_cells = self.sheets()
        rendered = [(page, title, self.sheet_fill(body, page)) for page, title, body in rendered]
        # The pages of the Tcl entries of the reference (tools/refdoc.tcl),
        # with each refdoc: link resolved.
        pages = self.refdoc_pages()
        self.looks = self.refdoc_looks()
        self.ref_pages = {p["title"]: p["page"] for p in pages}
        twins = self.look_twins(pages)
        bad = [f"{page}: {', '.join(labels)}" for page, labels, note in twins if not note]
        if bad:
            raise SystemExit("reference pictures with the same pixels and no note that says why:\n" + "\n".join(bad))
        ref_meta = {}
        for p in pages:
            body = re.sub(r'href="refdoc:([^"]*)"', lambda m, at=p["page"]: f'href="{html.escape(self.ref_link(html.unescape(m.group(1)), at))}"', p["body"])
            body = self.look_links(body, p["page"])
            # An option with a contact sheet links to it after its lead.
            for opt, sheet in (("-relief", "reliefs"), ("-cursor", "cursors")):
                body = re.sub(rf'(<h3 id="{opt}">.*?</h3><p class="ref-lead">.*?</p>)',
                              lambda m, sh=sheet, at=p["page"]: m.group(1) + f'<p class="ref-links">Each value side by side: <a href="{rel(at, f"sheets/{sh}/")}">the contact sheet of the {sh}</a></p>', body, count=1)
            self.anchors[p["page"]] = set(re.findall(r'id="([^"]+)"', body))
            ref_meta[p["page"]] = {"description": p["description"], "head": p["head"]}
            rendered.append((p["page"], p["title"], body))
        rendered = self.ref_index(rendered, pages)
        # The commands of the rail, by area (ztk#1001).
        order = ref_order([p for p in pages if re.fullmatch(r"reference/[^/]+/", p["page"])])
        self.ref_tops = [(p["title"], p["page"]) for _, p in order]
        self.ref_area_of = {p["page"]: area for area, p in order}
        # The pages of the reference in the order of the rail: each command,
        # then its subcommands.
        self.ref_seq = []
        for title, top in self.ref_tops:
            self.ref_seq.append((top, title))
            self.ref_seq += [(p["page"], p["title"]) for p in pages if p["page"].startswith(top) and p["page"] != top]
        self.ref_index_of = {page for page, _ in self.ref_seq}
        for src, page, anchor in self.links:
            if anchor not in self.anchors.get(page, set()):
                raise SystemExit(f"{src}: link to a missing anchor: {page}#{anchor}")
        landing = (SITE_DIR / "index.html").read_text(encoding="utf-8")
        # The tablet of the hero: only with its picture from the iPad Simulator.
        tablet = SHOTS / "ios-ipad-toy-lamplighter"
        if not tablet.with_name(tablet.name + "-light.png").is_file():
            landing = re.sub(r'\n *<div class="hl-tablet">.*?</div>', "", landing, flags=re.S)
        elif not tablet.with_name(tablet.name + "-dark.png").is_file():
            landing = re.sub(r'<source srcset="assets/shots/ios-ipad-[^"]*"[^>]*>', "", landing)
        # The live snippet of the landing page: docs/site/hero.tcl.
        hero = {"live": True, "name": "hero", "id": "live-hero", "alt": "The window of the snippet: a greeting form, a scale that drives a progress bar, and a switch",
                "still": True, "shot": (SHOTS / "widget-hero-light.png").is_file()}
        figure = self.live_figure(hero, (SITE_DIR / "hero.tcl").read_text(encoding="utf-8"), "").replace('class="live-demo"', 'class="live-demo stack"')
        landing = landing.replace("<!-- live: hero -->", figure)
        # A toy of a widget page on the landing page: `<!-- live: toy-NAME -->`.
        for name in re.findall(r"<!-- live: (toy-[a-z]+) -->", landing):
            code = next((g["code"] for g in self.toys() if g["name"] == name), None)
            if code is None:
                raise SystemExit(f"docs/site/index.html: no game docs/toys/{name[4:]}.tcl")
            meta = {"live": True, "name": name, "id": f"live-{name}", "alt": f"The toy {name[4:]} before it runs", "still": True,
                    "shot": (SHOTS / f"widget-{name}-light.png").is_file()}
            landing = landing.replace(f"<!-- live: {name} -->", self.live_figure(meta, code, ""))
        self.check_landing(landing)
        landing = self.poster_sizes(landing)
        landing = landing.replace("</head>", '<script type="module" src="assets/live.js"></script>\n</head>', 1)
        if 'data-name="toy-' in landing:
            landing = landing.replace("</head>", '<script type="module" src="assets/toys.js"></script>\n</head>', 1)
        if out.exists():
            shutil.rmtree(out)
        for page, title, body in rendered:
            folder = out / page
            folder.mkdir(parents=True, exist_ok=True)
            (folder / "index.html").write_text(self.document(page, title, body, ref_meta.get(page)), encoding="utf-8")
        (out / "index.html").write_text(landing, encoding="utf-8")
        # The search: the index, and the search page for Enter with no
        # result and for a browser with no JavaScript.
        sections = {page: section for _, page, section, _ in PAGES}
        descriptions = {page: m.get("description", "") for page, m in ref_meta.items()}
        index = search_index(rendered, sections, descriptions)
        (out / "search.json").write_text(index, encoding="utf-8")
        (out / "search.txt").write_text(search_text(rendered), encoding="utf-8")
        (out / "pane").mkdir()
        for name, text in search_panes(rendered):
            (out / name).write_text(text, encoding="utf-8")
        print(f"search.json: {len(index.encode()) // 1024} KB")
        (out / "search").mkdir()
        # The markup of fm::build::searchpage of Flight Manual with the
        # panel: the place of each part before panel.tcl fills it.
        search_body = ('<h1 id="search">Search</h1>\n<form class="search-page" role="search" action="./" method="get">\n'
                       '<label for="search-q">Words to find</label>\n'
                       '<input id="search-q" type="search" name="q" placeholder="Search the pages" autocomplete="off" spellcheck="false">\n'
                       '<button type="submit">Search</button>\n</form>\n'
                       '<div class="fm-page-bar"><p id="search-status" role="status"></p><p class="fm-page-keys" aria-hidden="true">'
                       '<kbd>↑↓</kbd> move <kbd>→</kbd> preview <kbd>Enter</kbd> open <kbd>Esc</kbd> clear</p></div>\n'
                       '<div id="fm-page" class="fm-page">\n<p id="fm-did" class="fm-did fm-hidden"></p>\n'
                       '<section id="fm-answer" class="fm-answer fm-hidden" aria-label="Answer"></section>\n'
                       '<div id="fm-strip" class="fm-strip fm-hidden"></div>\n'
                       '<p id="fm-none" class="fm-none fm-hidden"></p>\n'
                       '<div class="fm-cols"><div id="fm-list" role="listbox" aria-label="Search results"></div>'
                       '<div id="fm-pane" class="fm-pane fm-hidden" role="region" aria-label="Preview"></div></div>\n</div>\n'
                       '<noscript><p>The search needs JavaScript. The menu has each page.</p></noscript>\n')
        search_page = self.document("search/", "Search", search_body, {"description": "Search the pages of ztk."})
        search_page = search_page.replace("<body>", '<body class="fm-searchpage">', 1)
        (out / "search" / "index.html").write_text(search_page, encoding="utf-8")
        for name in APPS:
            page, text = self.app_page(name)
            (out / page).mkdir(parents=True, exist_ok=True)
            (out / page / "index.html").write_text(text, encoding="utf-8")
        (out / "assets").mkdir()
        for name in ("site.css", "reference.css", "favicon.svg", "live.js", "replay.js", "stage.js", "toys.js", "toysound.js", "showcase.js", "tabs.js", "app.js", "social.png"):
            shutil.copy(SITE_DIR / name, out / "assets" / name)
        web = search_files()
        for name in FM_SEARCH:
            shutil.copy(web / name, out / "assets" / Path(name).name)
        (out / "assets" / "t2u").mkdir()
        for name in FM_MAKE:
            shutil.copy(web.parent / name, out / "assets" / "t2u" / ("model.b64" if name.endswith(".b64") else Path(name).name))
        # The extension of the search, with the widgets that have a
        # picture with their default options (tools/ref-looks.tcl).
        # A picture of more than 10 KB stays out: the pane loads only small
        # pictures.
        widgets = sorted(d.name for d in self.looks.iterdir()
                         if all((d / f"default-{s}.png").is_file() and (d / f"default-{s}.png").stat().st_size <= 10240 for s in ("light", "dark")))
        # The widget and the options of each picture, for the live
        # widgets of the panel in ztk.wasm (ztk#1404): one Tcl list a line
        # of tools/ref-looks.tcl, each a slug and its make.
        make = [line for line in (self.looks.parent / "defaults.txt").read_text(encoding="utf-8").splitlines()
                if line.split(" ", 1)[0] in widgets]
        (out / "assets" / "search-ext.tcl").write_text(f"namespace eval ztk::search {{ variable widgets {{{' '.join(widgets)}}} }}\n"
                                                        + "namespace eval ztk::search { variable make {" + " ".join(make) + "} }\n"
                                                        + (SITE_DIR / "ref-widget.tcl").read_text(encoding="utf-8")
                                                        + (SITE_DIR / "search-ext.tcl").read_text(encoding="utf-8"), encoding="utf-8")
        # The pictures of tools/pictures.py and the stored pictures.
        shutil.copytree(SHOTS, out / "assets" / "shots")
        # The pictures of the widget reference (refdoc_looks).
        shutil.copytree(self.looks, out / "assets" / "looks")
        # The pictures of the contact sheets (sheets).
        shutil.copytree(self.sheet_dir, out / "assets" / "sheets", ignore=shutil.ignore_patterns("*.txt"))
        shutil.rmtree(self.sheet_dir.parent)
        shutil.copytree(self.why_dir, out / "assets" / "why", ignore=shutil.ignore_patterns("*.tsv", "start*.png"))
        shutil.rmtree(self.looks.parent)
        # The beetlebug site kit, without the template of the header.
        shutil.copytree(KIT_DIR, out / "assets" / "kit", ignore=shutil.ignore_patterns("*.html"))
        # The mascot: its SVG files, the script of its downloads, and its license note.
        shutil.copytree(SITE_DIR / "mascot", out / "assets" / "mascot")
        shutil.copytree(SITE_DIR / "replays", out / "assets" / "replays")
        # The live demos and the playground: the files of `zig build wasm`, when they exist.
        if self.live is not None:
            shutil.copytree(self.live, out / "play")
            print(f"copied the web build from {self.live} to {out / 'play'}")
            self.play_icon(out)
            self.bundle_apps(out)
        for old, new in REDIRECTS.items():
            if not new.startswith("https:"):
                page, _, frag = new.partition("#")
                if page not in self.anchors or (frag and frag not in self.anchors[page]):
                    raise SystemExit(f"redirect {old}: link to a missing page or anchor: {new}")
                new = rel(old, page) + (f"#{frag}" if frag else "")
            (out / old).mkdir(parents=True, exist_ok=True)
            target = html.escape(new)
            (out / old / "index.html").write_text(
                f'<!doctype html><meta charset="utf-8"><title>Moved</title>'
                f'<meta http-equiv="refresh" content="0; url={target}">'
                f'<link rel="canonical" href="{target}"><a href="{target}">This page moved.</a>\n',
                encoding="utf-8")
        self.agents(out, self.ref_tops)
        (out / ".nojekyll").write_text("", encoding="utf-8")
        self.sitemap(out, [""] + [p for p, _, _ in rendered] + ["search/"] + [a["page"] for a in APPS.values()])
        self.theme(out, self.live is not None)
        checked = self.check_pages(out)
        self.check_site_links(out)
        print(f"wrote {len(rendered) + 1} pages to {out}, and checked {checked} pages and sitemap.xml")


if __name__ == "__main__":
    # Use: build-docs.py [output folder] [--live zig-out/web]
    args = sys.argv[1:]
    live = None
    if "--live" in args:
        i = args.index("--live")
        live = Path(args[i + 1]).resolve()
        if not (live / "ztk.wasm").is_file():
            raise SystemExit(f"--live: no ztk.wasm in {live}: run zig build wasm first")
        del args[i : i + 2]
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(ROOT / "tools"))
    import pictures

    stored = SITE_DIR / "shots"
    with tempfile.TemporaryDirectory(prefix="ztk-shots-") as tmp:
        SHOTS = Path(tmp)
        for f in stored.iterdir():
            shutil.copy(f, SHOTS / f.name)
        made = pictures.make(SHOTS, log=lambda line: print(line, file=sys.stderr))
        # The still pictures of the apps of APPS.
        for name, app in APPS.items():
            for scheme in ("light", "dark"):
                shutil.copy(ROOT / app["dir"] / app["still"].format(scheme=scheme), SHOTS / f"{name}-live-{scheme}.png")
        both = sorted(set(made) & {f.name for f in stored.iterdir()})
        if both:
            raise SystemExit(f"docs/site/shots: tools/pictures.py makes these pictures, so they are not stored: {', '.join(both)}")
        b = Build()
        b.live = live
        b.run(Path(args[0]).resolve() if args else ROOT / "zig-out" / "docs-site")
