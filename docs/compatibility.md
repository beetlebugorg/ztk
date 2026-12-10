# Compatibility

ztk runs the test suite of Tk 8.6.16: 109 files with 10,280 tests, on the headless backend with the classic theme. The run is from 2026-12-10, at commit `04e94b75`. 1,420 of the tests do not apply to ztk. Of the 8,860 tests that apply, 7,794 pass (88.0 %) and 1,066 are open.

A test is open when it applies and does not pass. Each open test is a bug, a missing feature, or a message that differs. [Differences from Tk](differences.md) gives the differences that a script can see, and the [Tcl compatibility of ztcl](https://beetlebug.org/ztcl/compatibility/) gives the results of the language. `tools/tksuite.tcl` runs the suite, `tools/tksuite-bucket.tcl` gives each test that does not pass its result with the rules of `tools/tksuite-buckets.tsv`, and `tclsh tools/tksuite-bucket.tcl --pages` writes this page and the chart of the home page.

## Totals

| Tests | Count | Share of all tests |
|---|--:|--:|
| All tests | 10,280 | 100.0 % |
| Tests that apply | 8,860 | 86.2 % |
| Pass | 7,794 | 75.8 % |
| Open | 1,066 | 10.4 % |
| Do not apply | 1,420 | 13.8 % |

## What each result means

| Result | Applies | Meaning | Tests |
|---|---|---|--:|
| Pass | Yes | The test passes. | 7,794 |
| Bug | Yes | A bug in ztk. | 803 |
| Missing feature | Yes | ztk does not have the command, the option, or the behavior yet. A test that did not run because its file stopped early counts here too. | 89 |
| Message differs | Yes | The error message or the `-errorcode` differs from wish. | 174 |
| Tk internals | No | The test needs a C test command of the Tk test binary. | 594 |
| Other platform | No | The test is for Windows or macOS (Aqua), or needs a property of a real X11 display. | 550 |
| Exact fonts | No | The test needs the exact X fonts or the metrics of one font. ztk has its own fonts. | 126 |
| Skipped by wish too | No | wish 8.6.16 skips or fails the test too. | 150 |

## Open tests by area

Each test file has one area in `tools/tksuite-areas.tsv`. The table has the areas with the lowest pass rate first.

| Area | Files | Apply | Pass | Bug | Missing feature | Message differs | Pass % |
|---|--:|--:|--:|--:|--:|--:|--:|
| Images | 6 | 270 | 139 | 34 | 25 | 72 | 51.5 % |
| Fonts | 4 | 324 | 233 | 69 | 11 | 11 | 71.9 % |
| Clipboard and selection | 5 | 215 | 157 | 26 | 26 | 6 | 73.0 % |
| ttk widgets | 17 | 488 | 405 | 57 | 2 | 24 | 83.0 % |
| Events and bindings | 6 | 711 | 593 | 104 | 0 | 14 | 83.4 % |
| Window manager | 6 | 504 | 427 | 75 | 0 | 2 | 84.7 % |
| Core, options, and send | 20 | 484 | 414 | 39 | 20 | 11 | 85.5 % |
| Listbox | 1 | 340 | 303 | 35 | 0 | 2 | 89.1 % |
| Geometry managers | 6 | 572 | 516 | 45 | 0 | 11 | 90.2 % |
| Text | 8 | 1,723 | 1,573 | 150 | 0 | 0 | 91.3 % |
| Buttons, scales, and other classic widgets | 8 | 1,377 | 1,269 | 92 | 0 | 16 | 92.2 % |
| Entry and spinbox | 2 | 552 | 513 | 39 | 0 | 0 | 92.9 % |
| Menus | 5 | 792 | 745 | 37 | 5 | 5 | 94.1 % |
| Canvas | 7 | 309 | 308 | 1 | 0 | 0 | 99.7 % |
| Dialogs | 8 | 199 | 199 | 0 | 0 | 0 | 100.0 % |

## Open tests by file

The table has the files with the lowest pass rate first, so the worst file is at the top. A file with no test that applies has a dash in the column Pass % and comes last.

| File | Area | Apply | Pass | Bug | Missing feature | Message differs | Pass % |
|---|---|--:|--:|--:|--:|--:|--:|
| `safe.test` | Core, options, and send | 16 | 0 | 1 | 14 | 1 | 0.0 % |
| `imgPPM.test` | Images | 34 | 6 | 3 | 0 | 25 | 17.6 % |
| `safePrimarySelection.test` | Clipboard and selection | 60 | 14 | 22 | 24 | 0 | 23.3 % |
| `focus.test` | Events and bindings | 83 | 25 | 58 | 0 | 0 | 30.1 % |
| `unixEmbed.test` | Window manager | 21 | 7 | 14 | 0 | 0 | 33.3 % |
| `main.test` | Core, options, and send | 7 | 3 | 0 | 4 | 0 | 42.9 % |
| `fontchooser.test` | Fonts | 19 | 9 | 0 | 10 | 0 | 47.4 % |
| `imgPhoto.test` | Images | 144 | 71 | 9 | 23 | 41 | 49.3 % |
| `bitmap.test` | Images | 2 | 1 | 0 | 0 | 1 | 50.0 % |
| `imgBmap.test` | Images | 60 | 37 | 18 | 2 | 3 | 61.7 % |
| `textDisp.test` | Text | 394 | 280 | 114 | 0 | 0 | 71.1 % |
| `option.test` | Core, options, and send | 104 | 75 | 28 | 0 | 1 | 72.1 % |
| `ttk/entry.test` | ttk widgets | 37 | 27 | 9 | 0 | 1 | 73.0 % |
| `font.test` | Fonts | 256 | 187 | 57 | 1 | 11 | 73.0 % |
| `clipboard.test` | Clipboard and selection | 41 | 30 | 3 | 2 | 6 | 73.2 % |
| `ttk/combobox.test` | ttk widgets | 15 | 11 | 0 | 2 | 2 | 73.3 % |
| `unixWm.test` | Window manager | 205 | 151 | 54 | 0 | 0 | 73.7 % |
| `winfo.test` | Core, options, and send | 65 | 48 | 10 | 0 | 7 | 73.8 % |
| `unixFont.test` | Fonts | 49 | 37 | 12 | 0 | 0 | 75.5 % |
| `ttk/ttk.test` | ttk widgets | 97 | 74 | 12 | 0 | 11 | 76.3 % |
| `ttk/validate.test` | ttk widgets | 26 | 20 | 6 | 0 | 0 | 76.9 % |
| `textWind.test` | Text | 112 | 87 | 25 | 0 | 0 | 77.7 % |
| `image.test` | Images | 23 | 18 | 4 | 0 | 1 | 78.3 % |
| `ttk/treeview.test` | ttk widgets | 106 | 84 | 17 | 0 | 5 | 79.2 % |
| `ttk/image.test` | ttk widgets | 5 | 4 | 0 | 0 | 1 | 80.0 % |
| `ttk/panedwindow.test` | ttk widgets | 38 | 31 | 5 | 0 | 2 | 81.6 % |
| `grid.test` | Geometry managers | 193 | 160 | 28 | 0 | 5 | 82.9 % |
| `focusTcl.test` | Events and bindings | 42 | 35 | 7 | 0 | 0 | 83.3 % |
| `ttk/scrollbar.test` | ttk widgets | 6 | 5 | 0 | 0 | 1 | 83.3 % |
| `ttk/spinbox.test` | ttk widgets | 26 | 22 | 3 | 0 | 1 | 84.6 % |
| `scrollbar.test` | Buttons, scales, and other classic widgets | 145 | 123 | 22 | 0 | 0 | 84.8 % |
| `ttk/progressbar.test` | ttk widgets | 14 | 12 | 2 | 0 | 0 | 85.7 % |
| `imgPNG.test` | Images | 7 | 6 | 0 | 0 | 1 | 85.7 % |
| `ttk/checkbutton.test` | ttk widgets | 8 | 7 | 1 | 0 | 0 | 87.5 % |
| `ttk/radiobutton.test` | ttk widgets | 8 | 7 | 1 | 0 | 0 | 87.5 % |
| `place.test` | Geometry managers | 52 | 46 | 2 | 0 | 4 | 88.5 % |
| `listbox.test` | Listbox | 340 | 303 | 35 | 0 | 2 | 89.1 % |
| `button.test` | Buttons, scales, and other classic widgets | 388 | 347 | 28 | 0 | 13 | 89.4 % |
| `bind.test` | Events and bindings | 537 | 486 | 39 | 0 | 12 | 90.5 % |
| `pack.test` | Geometry managers | 190 | 173 | 15 | 0 | 2 | 91.1 % |
| `tk.test` | Core, options, and send | 36 | 33 | 0 | 2 | 1 | 91.7 % |
| `menubut.test` | Menus | 90 | 83 | 6 | 0 | 1 | 92.2 % |
| `spinbox.test` | Entry and spinbox | 291 | 269 | 22 | 0 | 0 | 92.4 % |
| `grab.test` | Events and bindings | 28 | 26 | 0 | 0 | 2 | 92.9 % |
| `menu.test` | Menus | 527 | 492 | 28 | 3 | 4 | 93.4 % |
| `entry.test` | Entry and spinbox | 261 | 244 | 17 | 0 | 0 | 93.5 % |
| `frame.test` | Buttons, scales, and other classic widgets | 171 | 160 | 10 | 0 | 1 | 93.6 % |
| `scale.test` | Buttons, scales, and other classic widgets | 190 | 180 | 10 | 0 | 0 | 94.7 % |
| `menuDraw.test` | Menus | 57 | 54 | 3 | 0 | 0 | 94.7 % |
| `unixSelect.test` | Clipboard and selection | 19 | 18 | 1 | 0 | 0 | 94.7 % |
| `panedwindow.test` | Buttons, scales, and other classic widgets | 425 | 403 | 20 | 0 | 2 | 94.8 % |
| `message.test` | Buttons, scales, and other classic widgets | 52 | 50 | 2 | 0 | 0 | 96.2 % |
| `wm.test` | Window manager | 252 | 243 | 7 | 0 | 2 | 96.4 % |
| `textMark.test` | Text | 46 | 45 | 1 | 0 | 0 | 97.8 % |
| `ttk/notebook.test` | ttk widgets | 58 | 57 | 1 | 0 | 0 | 98.3 % |
| `unixMenu.test` | Menus | 117 | 115 | 0 | 2 | 0 | 98.3 % |
| `textIndex.test` | Text | 148 | 146 | 2 | 0 | 0 | 98.6 % |
| `cursor.test` | Core, options, and send | 84 | 83 | 0 | 0 | 1 | 98.8 % |
| `canvText.test` | Canvas | 89 | 88 | 1 | 0 | 0 | 98.9 % |
| `text.test` | Text | 685 | 678 | 7 | 0 | 0 | 99.0 % |
| `textTag.test` | Text | 175 | 174 | 1 | 0 | 0 | 99.4 % |
| `bell.test` | Core, options, and send | 8 | 8 | 0 | 0 | 0 | 100.0 % |
| `bgerror.test` | Events and bindings | 3 | 3 | 0 | 0 | 0 | 100.0 % |
| `border.test` | Core, options, and send | 7 | 7 | 0 | 0 | 0 | 100.0 % |
| `busy.test` | Core, options, and send | 51 | 51 | 0 | 0 | 0 | 100.0 % |
| `canvImg.test` | Canvas | 11 | 11 | 0 | 0 | 0 | 100.0 % |
| `canvMoveto.test` | Canvas | 8 | 8 | 0 | 0 | 0 | 100.0 % |
| `canvPs.test` | Canvas | 10 | 10 | 0 | 0 | 0 | 100.0 % |
| `canvRect.test` | Canvas | 51 | 51 | 0 | 0 | 0 | 100.0 % |
| `canvWind.test` | Canvas | 5 | 5 | 0 | 0 | 0 | 100.0 % |
| `canvas.test` | Canvas | 135 | 135 | 0 | 0 | 0 | 100.0 % |
| `choosedir.test` | Dialogs | 13 | 13 | 0 | 0 | 0 | 100.0 % |
| `clrpick.test` | Dialogs | 16 | 16 | 0 | 0 | 0 | 100.0 % |
| `cmds.test` | Core, options, and send | 6 | 6 | 0 | 0 | 0 | 100.0 % |
| `color.test` | Core, options, and send | 4 | 4 | 0 | 0 | 0 | 100.0 % |
| `config.test` | Core, options, and send | 27 | 27 | 0 | 0 | 0 | 100.0 % |
| `dialog.test` | Dialogs | 6 | 6 | 0 | 0 | 0 | 100.0 % |
| `embed.test` | Window manager | 5 | 5 | 0 | 0 | 0 | 100.0 % |
| `event.test` | Events and bindings | 18 | 18 | 0 | 0 | 0 | 100.0 % |
| `filebox.test` | Dialogs | 95 | 95 | 0 | 0 | 0 | 100.0 % |
| `geometry.test` | Geometry managers | 14 | 14 | 0 | 0 | 0 | 100.0 % |
| `get.test` | Core, options, and send | 15 | 15 | 0 | 0 | 0 | 100.0 % |
| `msgbox.test` | Dialogs | 61 | 61 | 0 | 0 | 0 | 100.0 % |
| `obj.test` | Core, options, and send | 4 | 4 | 0 | 0 | 0 | 100.0 % |
| `oldpack.test` | Geometry managers | 105 | 105 | 0 | 0 | 0 | 100.0 % |
| `packgrid.test` | Geometry managers | 18 | 18 | 0 | 0 | 0 | 100.0 % |
| `raise.test` | Window manager | 21 | 21 | 0 | 0 | 0 | 100.0 % |
| `select.test` | Clipboard and selection | 95 | 95 | 0 | 0 | 0 | 100.0 % |
| `send.test` | Core, options, and send | 14 | 14 | 0 | 0 | 0 | 100.0 % |
| `textBTree.test` | Text | 138 | 138 | 0 | 0 | 0 | 100.0 % |
| `textImage.test` | Text | 25 | 25 | 0 | 0 | 0 | 100.0 % |
| `ttk/labelframe.test` | ttk widgets | 19 | 19 | 0 | 0 | 0 | 100.0 % |
| `ttk/layout.test` | ttk widgets | 2 | 2 | 0 | 0 | 0 | 100.0 % |
| `ttk/treetags.test` | ttk widgets | 23 | 23 | 0 | 0 | 0 | 100.0 % |
| `unixButton.test` | Buttons, scales, and other classic widgets | 6 | 6 | 0 | 0 | 0 | 100.0 % |
| `util.test` | Core, options, and send | 12 | 12 | 0 | 0 | 0 | 100.0 % |
| `visual.test` | Core, options, and send | 11 | 11 | 0 | 0 | 0 | 100.0 % |
| `winMenu.test` | Menus | 1 | 1 | 0 | 0 | 0 | 100.0 % |
| `window.test` | Core, options, and send | 13 | 13 | 0 | 0 | 0 | 100.0 % |
| `xmfbox.test` | Dialogs | 8 | 8 | 0 | 0 | 0 | 100.0 % |
| `ttk/vsapi.test` | ttk widgets | 0 | 0 | 0 | 0 | 0 | - |
| `visual_bb.test` | Core, options, and send | 0 | 0 | 0 | 0 | 0 | - |
| `winButton.test` | Buttons, scales, and other classic widgets | 0 | 0 | 0 | 0 | 0 | - |
| `winClipboard.test` | Clipboard and selection | 0 | 0 | 0 | 0 | 0 | - |
| `winDialog.test` | Dialogs | 0 | 0 | 0 | 0 | 0 | - |
| `winFont.test` | Fonts | 0 | 0 | 0 | 0 | 0 | - |
| `winMsgbox.test` | Dialogs | 0 | 0 | 0 | 0 | 0 | - |
| `winSend.test` | Core, options, and send | 0 | 0 | 0 | 0 | 0 | - |
| `winWm.test` | Window manager | 0 | 0 | 0 | 0 | 0 | - |

## Run the suite again

The repository has no copy of the Tk tests. `tools/fetch-tk.tcl` downloads the tag `core-8-6-16`. Then run the commands below. `tools/tksuite.tcl -o` writes the date and the commit of the run in the head of `docs/dev/tksuite-files.tsv`, and this page reads them there.

```sh
tclsh tools/tksuite.tcl -j 8 -o docs/dev/tksuite-files.tsv -p docs/dev/tksuite-tests.tsv
tclsh tools/tksuite-bucket.tcl -o docs/dev/tksuite-open.tsv
tclsh tools/tksuite-bucket.tcl --pages
```

`docs/dev/tksuite-tests.tsv` has each test with its result, and `docs/dev/tksuite-open.tsv` gives each open test its bucket and a reason.
