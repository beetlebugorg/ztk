# The docs site on Flight Manual

The docs site of ztk is built with [Flight Manual](https://github.com/beetlebugorg/flight-manual). It was built by `tools/build-docs.py` before the switch of 2026-12-06. The files of the site are in `docs/site/fm/`. Flight Manual is only the tool: `tools/site.tcl` gets it at a pinned commit, as `tools/docs/site.tcl` of ztcl does.

| File | What it has |
|---|---|
| `docs/site/fm/site.fm` | The site file: the title, the URL, the repository, the assets, and the plugin. |
| `docs/site/fm/pages.fm` | The list of pages and the groups of the menu, and the pages of the commands. `tools/check-commands.tcl` checks that each registered command has a line here. |
| `docs/site/fm/style/page.html`, `head.html` | The page template. The style sheets are the files of `docs/site/`, and the top bar is `docs/site/kit/bb-header.html`. |
| `docs/site/fm/style/fm.css` | Gives the menu and the notes of Flight Manual the look of the ztk site. |
| `docs/site/fm/ztk.tcl` | The plugin: the top bar, the references, the pages of the widget reference and their contact sheets, the live examples, the figures, the games, the replays, the widget grid, the tabs, the folded sections, the contact sheets of reliefs and cursors, the values of "Why ztk?", the app pages, the mascot cards, the landing page, and the redirects of old page paths. |
| `tools/site-prepare.tcl` | Writes each file that the plugin reads into `zig-out/fm`: the widget reference, the samples, the made pictures, the contact sheets, the values of "Why ztk?", the web build, the apps, and the size of each picture. So Flight Manual needs no `exec`. |
| `tools/site.tcl` | Gets Flight Manual at the pin, runs `tools/site-prepare.tcl`, and builds the site. |
| `tools/site-sheet.tcl` | Checks the contact sheets in a headless Chromium. |
| `tools/site-check.tcl` | Checks the built site and the files that it shows: the capabilities of `SECURITY.md`, the links of each `README.md`, and the tags of each page for search engines. |

## The contact sheet

Each page of the widget reference has a contact sheet right below its name: small pictures of the sample of the widget in the looks of ztk (Linux light and dark, a phone light and dark, Windows, and macOS), then the first row of its states. Each small picture shows only the box of the widgets in the sample, with 8 logical pixels around it, at the size that fills the cell (`boxes.txt` of `tools/samples.tcl`). Each picture links to its full size. The summary of the page follows the sheet. The preview of the search panel shows the sample in the look of the reader's system (`ztk::search::systemLook` of `docs/site/search-ext.tcl`). The page puts the user agent and the count of touch points into `<meta name="ztk-ua">`, and the Tcl reads it: a phone, a tablet, or an iPad gets the phone look, then macOS, Windows, and Linux for the rest. A word of the query, such as "windows" or "phone", still picks its look. A page with no sample in `zig-out/fm/samples/` gets no sheet. `tools/site-sheet.tcl` checks four pages at 1280 by 800 and at 390 by 844 in a headless Chromium: the place of the sheet, its pictures and links, and that it ends in the first screen.

## The live cells

The cells of Linux and of the phone run the sample script in the web build of ztk (`docs/site/sheet.js`), over the picture, with the same size and the same crop. The web build has no look of Windows or macOS, so those cells stay pictures, as do the states and the samples of a dialog. One cell starts when the sheet comes near the view: the Linux cell in the color scheme of the page. A tap starts each other cell, and the next tap opens the full picture.

`tools/site-live.tcl` measures the cells in a headless Chromium with the CPU 4 times slower. On 2026-12-06 it measured four pages (button, text, ttk::treeview, canvas):

| Mode | Time to live | Memory of the wasm |
|---|---|---|
| One cell | 1.2 to 2.1 s | 11 to 13 MB |
| Four cells | 1.8 to 3.0 s | 46 to 54 MB |

Four cells cost four times the memory and up to 1.2 s more, so the page starts one cell. `?sheet=all` in the URL starts each cell.

## Build it

1. Build the program and the web build: `zig build` and `zig build wasm`.
2. Build the site into OUT:

```sh
zig-out/bin/ztk --headless --allow interp,exec,file,channels,event,package,clock tools/site.tcl OUT
```

`-keep` keeps the files of `zig-out/fm` from the last run. `-fm DIR` uses a checkout of Flight Manual in place of the pin. `-fm-runner PROGRAM` runs Flight Manual on another program, such as `ztcl`. A change of the site that needs a newer Flight Manual changes `pin` in `tools/site.tcl` and the ref of `setup-ztcl` in `.github/workflows/docs.yml` and `ci.yml`.

CI runs Flight Manual on the ztcl of `setup-ztcl` of Flight Manual at the pin. The ztk program keeps the memory of a script until its end (ztk#1462), and the build of the search uses more than 6 GB in it. On ztcl, the full build takes about 4 min with a new model of the search by meaning, and 1 min with the model of the last build.

## The switch on 2026-12-06

CI, the gate, and the deploy build the site with `tools/site.tcl` and check it with `tools/site-check.tcl`. `tools/build-docs.py`, `tools/check-commands.py`, and `tools/docs-requirements.txt` are gone. `tools/check-commands.tcl` reads `docs/site/fm/pages.fm` in place of `COMMANDS`. The plugin adds an entry of the kind `option` to the search for each option of a page of the reference, with the hooks `page` and `search`: 879 entries, the same pages, anchors, titles, and lines as the old site.

The compare before the switch: the old site from `tools/build-docs.py OLD --live zig-out/web` at ztk a76a190a, and the new site from `tools/site.tcl` with Flight Manual 4a7e11cf. The pin is now f2f164fc. `tools/compare-sites.tcl OLD NEW -url https://beetlebug.org/ztk/` of Flight Manual gives:

| Check | Result |
|---|---|
| Pages | 892 in each site, 892 in both |
| Heading differences | 2,484: the anchor link `#` of Flight Manual on each heading, in the old and the new form |
| Links that differ | 1,242 anchor links of the headings; 280 links of the contact sheets; 145 links of the page `search/`, which has the page of Flight Manual, with no menu; the pager of `replay/` and `usecases/`, in another order; 2 links of the old site to command pages that the reference already has; and 1 link of the changelog |
| Links to the same file in another form, and bare URLs as links | 8 and 40 |
| Dead links | 0 |

`tools/site-check.tcl` passes on 832 pages (835 at the pin f2f164fc), and `tests/site-field.tcl` on 836 pages.

## The compare on 2026-12-06

The old site comes from `python3 -I tools/build-docs.py OLD --live zig-out/web`, and the new site from `tools/site.tcl`, on Linux x86_64 with a Debug build. `tools/compare-sites.tcl OLD NEW -url https://beetlebug.org/ztk/` of Flight Manual gives:

| Check | Result |
|---|---|
| Pages | 888 in the old site, 887 in the new site, 887 in both. Only the old site has `search/`: the new site has no search yet. |
| Heading differences | 0. Each of the 1,239 headings has the anchor link `#` of Flight Manual. |
| Link differences | 1,239 anchor links of the headings; 280 links of the contact sheets, which only the new site has; 1,265 bare URLs of the text as links; 8 links to the same file in another form; and 5 other links: the pager of `replay/` and `usecases/`, which have another order, and 2 links of the old site to command pages that the reference already has (`commands/photo/`, `commands/android/stack/`). |
| Dead links | 0 |

`tools/site-sheet.tcl` passes on 4 pages at 2 sizes (8 checks).

## The first compare

The result on 2026-12-02, with ztk at 132a4f3 (before the contact sheets), on Linux x86_64. The old site comes from `python3 tools/build-docs.py OLD`, with no `--live`. `tools/compare-sites.tcl OLD NEW -url https://beetlebug.org/ztk/` gives:

| Check | Result |
|---|---|
| Pages | 845 in each site, 845 in both (with the redirect pages) |
| Heading differences | 0 |
| Links to the same file in another form | 8 |
| Bare URLs of the text as links | 39 |
| Link differences not explained | 0 |
| Dead links | 3: the links of the landing page to `play/`, the web build. A build with no `--live` has no `play/` folder, in both sites. |

The time of a build: 14.5 s for `build-docs.py`, with `refdoc.tcl` and `ref-looks.tcl`, and 1.6 s for Flight Manual after `prepare.sh`.

The compare of the pictures: 10 pages (overview, install, quick start, widgets, `widgets/basic/`, `platforms/ios/`, commands, `reference/bind/`, the games, and the FAQ), each in the light, the dark, and the phone view of `tests/browser.mjs`, in Chromium. `compare -metric AE -fuzz 2%` of ImageMagick counts the pixels that differ:

| Part | Pixels that differ |
|---|---|
| The main part of each page, light | 0, and 196 on the overview (the autolinks) |
| Each page on a phone, where the menu is closed | 0 to 219 |
| The menu at the left, light and dark | 2,800 to 11,400 on each page |

The menu differs in one place. In the old site, a section of a group, such as iOS of Platforms or Desktop of Commands, is a closed `<details>` under the name of the group, and it shows on each page. In Flight Manual, a section is a part of its group, and it shows only when the group is open. The links of the menu are the same.

## What differs

- The search: the site has the panel of Flight Manual (`panel 1`) and its page `search/`, with the extension of ztk (`docs/site/search-ext.tcl`, as `assets/ztk-search.tcl` with the lists of `tools/site-prepare.tcl`). A page of the reference is an entry of the kind `command` or `subcommand` with its usage line. The old site also had an entry for each option of a command. The build with the search takes about 12 GB and 9 min; a fix in Flight Manual is in progress.
- The menu: the sections of a group, as above. A step of a game tutorial has no class `step`, so it has no indent.
- `llms.txt` has no part "For agents" with the links to `api.json` and `llms-full.txt`.
- The `<title>` of a page of the widget reference has no words "Tk widget".
- The checks of the repository, such as the table of capabilities of `SECURITY.md` and the links of each `README.md`, stay in ztk.
