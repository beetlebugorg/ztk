# Compatibility

ztk runs the test suite of Tk 8.6.16: 109 files with 10,226 tests, on the headless backend with the classic theme. The run is from 2026-12-10, at commit `04e94b75`. 1,363 of the tests do not apply to ztk. Of the 8,863 tests that apply, 6,995 pass (78.9 %) and 1,868 are open.

A test is open when it applies and does not pass. Each open test is a bug, a missing feature, or a message that differs. [Differences from Tk](differences.md) gives the differences that a script can see, and the [Tcl compatibility of ztcl](https://beetlebug.org/ztcl/compatibility/) gives the results of the language. `tools/tksuite.tcl` runs the suite, `tools/tksuite-bucket.tcl` gives each test that does not pass its result with the rules of `tools/tksuite-buckets.tsv`, and `tclsh tools/tksuite-bucket.tcl --pages` writes this page and the chart of the home page.

## Totals

| Tests | Count | Share of all tests |
|---|--:|--:|
| All tests | 10,226 | 100.0 % |
| Tests that apply | 8,863 | 86.7 % |
| Pass | 6,995 | 68.4 % |
| Open | 1,868 | 18.3 % |
| Do not apply | 1,363 | 13.3 % |

## What each result means

| Result | Applies | Meaning | Tests |
|---|---|---|--:|
| Pass | Yes | The test passes. | 6,995 |
| Bug | Yes | A bug in ztk. | 1,118 |
| Missing feature | Yes | ztk does not have the command, the option, or the behavior yet. A test that did not run because its file stopped early counts here too. | 387 |
| Message differs | Yes | The error message or the `-errorcode` differs from wish. | 363 |
| Tk internals | No | The test needs a C test command of the Tk test binary. | 558 |
| Other platform | No | The test is for Windows or macOS (Aqua), or needs a property of a real X11 display. | 548 |
| Exact fonts | No | The test needs the exact X fonts or the metrics of one font. ztk has its own fonts. | 126 |
| Skipped by wish too | No | wish 8.6.16 skips or fails the test too. | 131 |

## Open tests by area

Each test file has one area in `tools/tksuite-areas.tsv`. The table has the areas with the lowest pass rate first.

| Area | Files | Apply | Pass | Bug | Missing feature | Message differs | Pass % |
|---|--:|--:|--:|--:|--:|--:|--:|
| Clipboard and selection | 5 | 215 | 79 | 39 | 68 | 29 | 36.7 % |
| Window manager | 6 | 534 | 213 | 178 | 73 | 70 | 39.9 % |
| Dialogs | 8 | 203 | 95 | 98 | 0 | 10 | 46.8 % |
| Images | 6 | 269 | 139 | 31 | 27 | 72 | 51.7 % |
| Events and bindings | 6 | 686 | 371 | 109 | 165 | 41 | 54.1 % |
| Core, options, and send | 20 | 482 | 332 | 62 | 36 | 52 | 68.9 % |
| Fonts | 4 | 323 | 227 | 68 | 11 | 17 | 70.3 % |
| ttk widgets | 17 | 488 | 362 | 92 | 2 | 32 | 74.2 % |
| Geometry managers | 6 | 572 | 488 | 70 | 0 | 14 | 85.3 % |
| Listbox | 1 | 340 | 303 | 35 | 0 | 2 | 89.1 % |
| Text | 8 | 1,723 | 1,565 | 158 | 0 | 0 | 90.8 % |
| Buttons, scales, and other classic widgets | 8 | 1,377 | 1,257 | 101 | 0 | 19 | 91.3 % |
| Entry and spinbox | 2 | 552 | 513 | 39 | 0 | 0 | 92.9 % |
| Menus | 5 | 790 | 743 | 37 | 5 | 5 | 94.1 % |
| Canvas | 7 | 309 | 308 | 1 | 0 | 0 | 99.7 % |

## Open tests by file

The table has the files with the lowest pass rate first, so the worst file is at the top. A file with no test that applies has a dash in the column Pass % and comes last.

| File | Area | Apply | Pass | Bug | Missing feature | Message differs | Pass % |
|---|---|--:|--:|--:|--:|--:|--:|
| `focus.test` | Events and bindings | 58 | 0 | 0 | 58 | 0 | 0.0 % |
| `unixEmbed.test` | Window manager | 56 | 0 | 0 | 56 | 0 | 0.0 % |
| `safe.test` | Core, options, and send | 16 | 0 | 1 | 14 | 1 | 0.0 % |
| `unixButton.test` | Buttons, scales, and other classic widgets | 6 | 0 | 6 | 0 | 0 | 0.0 % |
| `main.test` | Core, options, and send | 5 | 0 | 0 | 5 | 0 | 0.0 % |
| `color.test` | Core, options, and send | 4 | 0 | 0 | 0 | 4 | 0.0 % |
| `bgerror.test` | Events and bindings | 3 | 0 | 3 | 0 | 0 | 0.0 % |
| `ttk/layout.test` | ttk widgets | 2 | 0 | 1 | 0 | 1 | 0.0 % |
| `unixSelect.test` | Clipboard and selection | 19 | 1 | 0 | 18 | 0 | 5.3 % |
| `fontchooser.test` | Fonts | 19 | 3 | 0 | 10 | 6 | 15.8 % |
| `imgPPM.test` | Images | 34 | 6 | 3 | 0 | 25 | 17.6 % |
| `ttk/labelframe.test` | ttk widgets | 19 | 4 | 11 | 0 | 4 | 21.1 % |
| `window.test` | Core, options, and send | 13 | 3 | 1 | 9 | 0 | 23.1 % |
| `safePrimarySelection.test` | Clipboard and selection | 60 | 14 | 22 | 24 | 0 | 23.3 % |
| `msgbox.test` | Dialogs | 61 | 16 | 45 | 0 | 0 | 26.2 % |
| `dialog.test` | Dialogs | 6 | 2 | 3 | 0 | 1 | 33.3 % |
| `select.test` | Clipboard and selection | 95 | 34 | 15 | 23 | 23 | 35.8 % |
| `unixWm.test` | Window manager | 205 | 81 | 121 | 3 | 0 | 39.5 % |
| `embed.test` | Window manager | 5 | 2 | 0 | 0 | 3 | 40.0 % |
| `tk.test` | Core, options, and send | 36 | 15 | 8 | 2 | 11 | 41.7 % |
| `busy.test` | Core, options, and send | 51 | 22 | 7 | 0 | 22 | 43.1 % |
| `raise.test` | Window manager | 21 | 10 | 11 | 0 | 0 | 47.6 % |
| `wm.test` | Window manager | 247 | 120 | 46 | 14 | 67 | 48.6 % |
| `imgPhoto.test` | Images | 144 | 71 | 9 | 23 | 41 | 49.3 % |
| `clrpick.test` | Dialogs | 16 | 8 | 7 | 0 | 1 | 50.0 % |
| `send.test` | Core, options, and send | 14 | 7 | 2 | 5 | 0 | 50.0 % |
| `bitmap.test` | Images | 2 | 1 | 0 | 0 | 1 | 50.0 % |
| `ttk/notebook.test` | ttk widgets | 58 | 31 | 24 | 0 | 3 | 53.4 % |
| `choosedir.test` | Dialogs | 13 | 7 | 6 | 0 | 0 | 53.8 % |
| `filebox.test` | Dialogs | 99 | 54 | 37 | 0 | 8 | 54.5 % |
| `event.test` | Events and bindings | 18 | 10 | 8 | 0 | 0 | 55.6 % |
| `packgrid.test` | Geometry managers | 18 | 10 | 8 | 0 | 0 | 55.6 % |
| `bind.test` | Events and bindings | 537 | 303 | 91 | 107 | 36 | 56.4 % |
| `geometry.test` | Geometry managers | 14 | 8 | 6 | 0 | 0 | 57.1 % |
| `imgBmap.test` | Images | 60 | 37 | 18 | 2 | 3 | 61.7 % |
| `bell.test` | Core, options, and send | 8 | 5 | 0 | 0 | 3 | 62.5 % |
| `winfo.test` | Core, options, and send | 65 | 43 | 15 | 0 | 7 | 66.2 % |
| `place.test` | Geometry managers | 52 | 35 | 13 | 0 | 4 | 67.3 % |
| `textDisp.test` | Text | 394 | 277 | 117 | 0 | 0 | 70.3 % |
| `option.test` | Core, options, and send | 104 | 75 | 27 | 1 | 1 | 72.1 % |
| `visual.test` | Core, options, and send | 11 | 8 | 1 | 0 | 2 | 72.7 % |
| `ttk/entry.test` | ttk widgets | 37 | 27 | 9 | 0 | 1 | 73.0 % |
| `clipboard.test` | Clipboard and selection | 41 | 30 | 2 | 3 | 6 | 73.2 % |
| `font.test` | Fonts | 255 | 187 | 56 | 1 | 11 | 73.3 % |
| `ttk/combobox.test` | ttk widgets | 15 | 11 | 0 | 2 | 2 | 73.3 % |
| `textWind.test` | Text | 112 | 83 | 29 | 0 | 0 | 74.1 % |
| `unixFont.test` | Fonts | 49 | 37 | 12 | 0 | 0 | 75.5 % |
| `ttk/ttk.test` | ttk widgets | 97 | 74 | 12 | 0 | 11 | 76.3 % |
| `ttk/validate.test` | ttk widgets | 26 | 20 | 6 | 0 | 0 | 76.9 % |
| `ttk/treeview.test` | ttk widgets | 106 | 84 | 17 | 0 | 5 | 79.2 % |
| `ttk/image.test` | ttk widgets | 5 | 4 | 0 | 0 | 1 | 80.0 % |
| `grid.test` | Geometry managers | 193 | 157 | 28 | 0 | 8 | 81.3 % |
| `ttk/panedwindow.test` | ttk widgets | 38 | 31 | 5 | 0 | 2 | 81.6 % |
| `image.test` | Images | 22 | 18 | 1 | 2 | 1 | 81.8 % |
| `grab.test` | Events and bindings | 28 | 23 | 0 | 0 | 5 | 82.1 % |
| `focusTcl.test` | Events and bindings | 42 | 35 | 7 | 0 | 0 | 83.3 % |
| `ttk/scrollbar.test` | ttk widgets | 6 | 5 | 0 | 0 | 1 | 83.3 % |
| `ttk/spinbox.test` | ttk widgets | 26 | 22 | 3 | 0 | 1 | 84.6 % |
| `scrollbar.test` | Buttons, scales, and other classic widgets | 145 | 123 | 22 | 0 | 0 | 84.8 % |
| `ttk/progressbar.test` | ttk widgets | 14 | 12 | 2 | 0 | 0 | 85.7 % |
| `imgPNG.test` | Images | 7 | 6 | 0 | 0 | 1 | 85.7 % |
| `ttk/checkbutton.test` | ttk widgets | 8 | 7 | 1 | 0 | 0 | 87.5 % |
| `ttk/radiobutton.test` | ttk widgets | 8 | 7 | 1 | 0 | 0 | 87.5 % |
| `listbox.test` | Listbox | 340 | 303 | 35 | 0 | 2 | 89.1 % |
| `button.test` | Buttons, scales, and other classic widgets | 388 | 347 | 28 | 0 | 13 | 89.4 % |
| `pack.test` | Geometry managers | 190 | 173 | 15 | 0 | 2 | 91.1 % |
| `frame.test` | Buttons, scales, and other classic widgets | 171 | 156 | 13 | 0 | 2 | 91.2 % |
| `menubut.test` | Menus | 90 | 83 | 6 | 0 | 1 | 92.2 % |
| `spinbox.test` | Entry and spinbox | 291 | 269 | 22 | 0 | 0 | 92.4 % |
| `menuDraw.test` | Menus | 57 | 53 | 4 | 0 | 0 | 93.0 % |
| `entry.test` | Entry and spinbox | 261 | 244 | 17 | 0 | 0 | 93.5 % |
| `scale.test` | Buttons, scales, and other classic widgets | 190 | 178 | 10 | 0 | 2 | 93.7 % |
| `menu.test` | Menus | 525 | 492 | 26 | 3 | 4 | 93.7 % |
| `panedwindow.test` | Buttons, scales, and other classic widgets | 425 | 403 | 20 | 0 | 2 | 94.8 % |
| `message.test` | Buttons, scales, and other classic widgets | 52 | 50 | 2 | 0 | 0 | 96.2 % |
| `unixMenu.test` | Menus | 117 | 114 | 1 | 2 | 0 | 97.4 % |
| `textMark.test` | Text | 46 | 45 | 1 | 0 | 0 | 97.8 % |
| `textIndex.test` | Text | 148 | 146 | 2 | 0 | 0 | 98.6 % |
| `cursor.test` | Core, options, and send | 84 | 83 | 0 | 0 | 1 | 98.8 % |
| `textTag.test` | Text | 175 | 173 | 2 | 0 | 0 | 98.9 % |
| `canvText.test` | Canvas | 89 | 88 | 1 | 0 | 0 | 98.9 % |
| `text.test` | Text | 685 | 678 | 7 | 0 | 0 | 99.0 % |
| `border.test` | Core, options, and send | 7 | 7 | 0 | 0 | 0 | 100.0 % |
| `canvImg.test` | Canvas | 11 | 11 | 0 | 0 | 0 | 100.0 % |
| `canvMoveto.test` | Canvas | 8 | 8 | 0 | 0 | 0 | 100.0 % |
| `canvPs.test` | Canvas | 10 | 10 | 0 | 0 | 0 | 100.0 % |
| `canvRect.test` | Canvas | 51 | 51 | 0 | 0 | 0 | 100.0 % |
| `canvWind.test` | Canvas | 5 | 5 | 0 | 0 | 0 | 100.0 % |
| `canvas.test` | Canvas | 135 | 135 | 0 | 0 | 0 | 100.0 % |
| `cmds.test` | Core, options, and send | 6 | 6 | 0 | 0 | 0 | 100.0 % |
| `config.test` | Core, options, and send | 27 | 27 | 0 | 0 | 0 | 100.0 % |
| `get.test` | Core, options, and send | 15 | 15 | 0 | 0 | 0 | 100.0 % |
| `obj.test` | Core, options, and send | 4 | 4 | 0 | 0 | 0 | 100.0 % |
| `oldpack.test` | Geometry managers | 105 | 105 | 0 | 0 | 0 | 100.0 % |
| `textBTree.test` | Text | 138 | 138 | 0 | 0 | 0 | 100.0 % |
| `textImage.test` | Text | 25 | 25 | 0 | 0 | 0 | 100.0 % |
| `ttk/treetags.test` | ttk widgets | 23 | 23 | 0 | 0 | 0 | 100.0 % |
| `util.test` | Core, options, and send | 12 | 12 | 0 | 0 | 0 | 100.0 % |
| `winMenu.test` | Menus | 1 | 1 | 0 | 0 | 0 | 100.0 % |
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
