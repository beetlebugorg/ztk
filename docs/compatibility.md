# Compatibility

ztk runs the test suite of Tk 8.6.16: 109 files with 10,222 tests, on the headless backend with the classic theme. The run is from 2026-12-11, at commit `e0f1b12f`. 1,249 of the tests do not apply to ztk. Of the 8,973 tests that apply, 8,961 pass (99.9 %) and 12 are open.

ztk runs the test suite of Tk 9.1.0 too: 119 files with 12,159 tests. Of the 10,683 tests that apply, 10,002 pass (93.6 %). [Tk 9.1.0](#tk-910) has its totals and its files.

| Suite | Tests | Apply | Pass | Pass rate |
|---|--:|--:|--:|--:|
| Tk 8.6.16 | 10,222 | 8,973 | 8,961 | 99.9 % |
| Tk 9.1.0 | 12,159 | 10,683 | 10,002 | 93.6 % |

The pass rate is the count of the tests that pass, divided by the count of the tests that apply. A test that real wish of the same release skips or fails does not apply.

A test is open when it applies and does not pass. Each open test is a bug, a missing feature, or a message that differs. [Differences from Tk](differences.md) gives the differences that a script can see, and the [Tcl compatibility of ztcl](https://beetlebug.org/ztcl/compatibility/) gives the results of the language. `tools/tksuite.tcl` runs the suite, `tools/tksuite-bucket.tcl` gives each test that does not pass its result with the rules of `tools/tksuite-buckets.tsv`, and `tclsh tools/tksuite-bucket.tcl --pages` writes this page and the chart of the home page.

## Totals

| Tests | Count | Share of all tests |
|---|--:|--:|
| All tests | 10,222 | 100.0 % |
| Tests that apply | 8,973 | 87.8 % |
| Pass | 8,961 | 87.7 % |
| Open | 12 | 0.1 % |
| Do not apply | 1,249 | 12.2 % |

## What each result means

| Result | Applies | Meaning | Tests |
|---|---|---|--:|
| Pass | Yes | The test passes. | 8,961 |
| Bug | Yes | A bug in ztk. | 12 |
| Missing feature | Yes | ztk does not have the command, the option, or the behavior yet. A test that did not run because its file stopped early counts here too. | 0 |
| Message differs | Yes | The error message or the `-errorcode` differs from wish. | 0 |
| Tk internals | No | The test needs a C test command of the Tk test binary. | 440 |
| Other platform | No | The test is for Windows or macOS (Aqua), or needs a property of a real X11 display. | 548 |
| Exact fonts | No | The test needs the exact X fonts or the metrics of one font. ztk has its own fonts. | 126 |
| Skipped by wish too | No | wish 8.6.16 skips or fails the test too. | 135 |

## Open tests by area

Each test file has one area in `tools/tksuite-areas.tsv`. The table has the areas with the lowest pass rate first.

| Area | Files | Apply | Pass | Bug | Missing feature | Message differs | Pass % |
|---|--:|--:|--:|--:|--:|--:|--:|
| Fonts | 4 | 327 | 315 | 12 | 0 | 0 | 96.3 % |
| Buttons, scales, and other classic widgets | 8 | 1,393 | 1,393 | 0 | 0 | 0 | 100.0 % |
| Canvas | 7 | 382 | 382 | 0 | 0 | 0 | 100.0 % |
| Clipboard and selection | 5 | 215 | 215 | 0 | 0 | 0 | 100.0 % |
| Core, options, and send | 20 | 487 | 487 | 0 | 0 | 0 | 100.0 % |
| Dialogs | 8 | 199 | 199 | 0 | 0 | 0 | 100.0 % |
| Entry and spinbox | 2 | 552 | 552 | 0 | 0 | 0 | 100.0 % |
| Events and bindings | 6 | 653 | 653 | 0 | 0 | 0 | 100.0 % |
| Geometry managers | 6 | 576 | 576 | 0 | 0 | 0 | 100.0 % |
| Images | 6 | 298 | 298 | 0 | 0 | 0 | 100.0 % |
| Listbox | 1 | 340 | 340 | 0 | 0 | 0 | 100.0 % |
| Menus | 5 | 816 | 816 | 0 | 0 | 0 | 100.0 % |
| Text | 8 | 1,723 | 1,723 | 0 | 0 | 0 | 100.0 % |
| Window manager | 6 | 524 | 524 | 0 | 0 | 0 | 100.0 % |
| ttk widgets | 17 | 488 | 488 | 0 | 0 | 0 | 100.0 % |

## Open tests by file

The table has the files with the lowest pass rate first, so the worst file is at the top. A file with no test that applies has a dash in the column Pass % and comes last.

| File | Area | Apply | Pass | Bug | Missing feature | Message differs | Pass % |
|---|---|--:|--:|--:|--:|--:|--:|
| `unixFont.test` | Fonts | 49 | 37 | 12 | 0 | 0 | 75.5 % |
| `bell.test` | Core, options, and send | 8 | 8 | 0 | 0 | 0 | 100.0 % |
| `bgerror.test` | Events and bindings | 3 | 3 | 0 | 0 | 0 | 100.0 % |
| `bind.test` | Events and bindings | 537 | 537 | 0 | 0 | 0 | 100.0 % |
| `bitmap.test` | Images | 2 | 2 | 0 | 0 | 0 | 100.0 % |
| `border.test` | Core, options, and send | 7 | 7 | 0 | 0 | 0 | 100.0 % |
| `busy.test` | Core, options, and send | 51 | 51 | 0 | 0 | 0 | 100.0 % |
| `button.test` | Buttons, scales, and other classic widgets | 401 | 401 | 0 | 0 | 0 | 100.0 % |
| `canvImg.test` | Canvas | 84 | 84 | 0 | 0 | 0 | 100.0 % |
| `canvMoveto.test` | Canvas | 8 | 8 | 0 | 0 | 0 | 100.0 % |
| `canvPs.test` | Canvas | 10 | 10 | 0 | 0 | 0 | 100.0 % |
| `canvRect.test` | Canvas | 51 | 51 | 0 | 0 | 0 | 100.0 % |
| `canvText.test` | Canvas | 89 | 89 | 0 | 0 | 0 | 100.0 % |
| `canvWind.test` | Canvas | 5 | 5 | 0 | 0 | 0 | 100.0 % |
| `canvas.test` | Canvas | 135 | 135 | 0 | 0 | 0 | 100.0 % |
| `choosedir.test` | Dialogs | 13 | 13 | 0 | 0 | 0 | 100.0 % |
| `clipboard.test` | Clipboard and selection | 41 | 41 | 0 | 0 | 0 | 100.0 % |
| `clrpick.test` | Dialogs | 16 | 16 | 0 | 0 | 0 | 100.0 % |
| `cmds.test` | Core, options, and send | 6 | 6 | 0 | 0 | 0 | 100.0 % |
| `color.test` | Core, options, and send | 4 | 4 | 0 | 0 | 0 | 100.0 % |
| `config.test` | Core, options, and send | 27 | 27 | 0 | 0 | 0 | 100.0 % |
| `cursor.test` | Core, options, and send | 84 | 84 | 0 | 0 | 0 | 100.0 % |
| `dialog.test` | Dialogs | 6 | 6 | 0 | 0 | 0 | 100.0 % |
| `embed.test` | Window manager | 5 | 5 | 0 | 0 | 0 | 100.0 % |
| `entry.test` | Entry and spinbox | 261 | 261 | 0 | 0 | 0 | 100.0 % |
| `event.test` | Events and bindings | 18 | 18 | 0 | 0 | 0 | 100.0 % |
| `filebox.test` | Dialogs | 95 | 95 | 0 | 0 | 0 | 100.0 % |
| `focus.test` | Events and bindings | 25 | 25 | 0 | 0 | 0 | 100.0 % |
| `focusTcl.test` | Events and bindings | 42 | 42 | 0 | 0 | 0 | 100.0 % |
| `font.test` | Fonts | 259 | 259 | 0 | 0 | 0 | 100.0 % |
| `fontchooser.test` | Fonts | 19 | 19 | 0 | 0 | 0 | 100.0 % |
| `frame.test` | Buttons, scales, and other classic widgets | 173 | 173 | 0 | 0 | 0 | 100.0 % |
| `geometry.test` | Geometry managers | 14 | 14 | 0 | 0 | 0 | 100.0 % |
| `get.test` | Core, options, and send | 15 | 15 | 0 | 0 | 0 | 100.0 % |
| `grab.test` | Events and bindings | 28 | 28 | 0 | 0 | 0 | 100.0 % |
| `grid.test` | Geometry managers | 193 | 193 | 0 | 0 | 0 | 100.0 % |
| `image.test` | Images | 50 | 50 | 0 | 0 | 0 | 100.0 % |
| `imgBmap.test` | Images | 60 | 60 | 0 | 0 | 0 | 100.0 % |
| `imgPNG.test` | Images | 7 | 7 | 0 | 0 | 0 | 100.0 % |
| `imgPPM.test` | Images | 34 | 34 | 0 | 0 | 0 | 100.0 % |
| `imgPhoto.test` | Images | 145 | 145 | 0 | 0 | 0 | 100.0 % |
| `listbox.test` | Listbox | 340 | 340 | 0 | 0 | 0 | 100.0 % |
| `main.test` | Core, options, and send | 7 | 7 | 0 | 0 | 0 | 100.0 % |
| `menu.test` | Menus | 532 | 532 | 0 | 0 | 0 | 100.0 % |
| `menuDraw.test` | Menus | 62 | 62 | 0 | 0 | 0 | 100.0 % |
| `menubut.test` | Menus | 98 | 98 | 0 | 0 | 0 | 100.0 % |
| `message.test` | Buttons, scales, and other classic widgets | 52 | 52 | 0 | 0 | 0 | 100.0 % |
| `msgbox.test` | Dialogs | 61 | 61 | 0 | 0 | 0 | 100.0 % |
| `obj.test` | Core, options, and send | 4 | 4 | 0 | 0 | 0 | 100.0 % |
| `oldpack.test` | Geometry managers | 105 | 105 | 0 | 0 | 0 | 100.0 % |
| `option.test` | Core, options, and send | 104 | 104 | 0 | 0 | 0 | 100.0 % |
| `pack.test` | Geometry managers | 192 | 192 | 0 | 0 | 0 | 100.0 % |
| `packgrid.test` | Geometry managers | 18 | 18 | 0 | 0 | 0 | 100.0 % |
| `panedwindow.test` | Buttons, scales, and other classic widgets | 425 | 425 | 0 | 0 | 0 | 100.0 % |
| `place.test` | Geometry managers | 54 | 54 | 0 | 0 | 0 | 100.0 % |
| `raise.test` | Window manager | 21 | 21 | 0 | 0 | 0 | 100.0 % |
| `safe.test` | Core, options, and send | 16 | 16 | 0 | 0 | 0 | 100.0 % |
| `safePrimarySelection.test` | Clipboard and selection | 60 | 60 | 0 | 0 | 0 | 100.0 % |
| `scale.test` | Buttons, scales, and other classic widgets | 190 | 190 | 0 | 0 | 0 | 100.0 % |
| `scrollbar.test` | Buttons, scales, and other classic widgets | 145 | 145 | 0 | 0 | 0 | 100.0 % |
| `select.test` | Clipboard and selection | 95 | 95 | 0 | 0 | 0 | 100.0 % |
| `send.test` | Core, options, and send | 14 | 14 | 0 | 0 | 0 | 100.0 % |
| `spinbox.test` | Entry and spinbox | 291 | 291 | 0 | 0 | 0 | 100.0 % |
| `text.test` | Text | 685 | 685 | 0 | 0 | 0 | 100.0 % |
| `textBTree.test` | Text | 138 | 138 | 0 | 0 | 0 | 100.0 % |
| `textDisp.test` | Text | 394 | 394 | 0 | 0 | 0 | 100.0 % |
| `textImage.test` | Text | 25 | 25 | 0 | 0 | 0 | 100.0 % |
| `textIndex.test` | Text | 148 | 148 | 0 | 0 | 0 | 100.0 % |
| `textMark.test` | Text | 46 | 46 | 0 | 0 | 0 | 100.0 % |
| `textTag.test` | Text | 175 | 175 | 0 | 0 | 0 | 100.0 % |
| `textWind.test` | Text | 112 | 112 | 0 | 0 | 0 | 100.0 % |
| `tk.test` | Core, options, and send | 36 | 36 | 0 | 0 | 0 | 100.0 % |
| `ttk/checkbutton.test` | ttk widgets | 8 | 8 | 0 | 0 | 0 | 100.0 % |
| `ttk/combobox.test` | ttk widgets | 15 | 15 | 0 | 0 | 0 | 100.0 % |
| `ttk/entry.test` | ttk widgets | 37 | 37 | 0 | 0 | 0 | 100.0 % |
| `ttk/image.test` | ttk widgets | 5 | 5 | 0 | 0 | 0 | 100.0 % |
| `ttk/labelframe.test` | ttk widgets | 19 | 19 | 0 | 0 | 0 | 100.0 % |
| `ttk/layout.test` | ttk widgets | 2 | 2 | 0 | 0 | 0 | 100.0 % |
| `ttk/notebook.test` | ttk widgets | 58 | 58 | 0 | 0 | 0 | 100.0 % |
| `ttk/panedwindow.test` | ttk widgets | 38 | 38 | 0 | 0 | 0 | 100.0 % |
| `ttk/progressbar.test` | ttk widgets | 14 | 14 | 0 | 0 | 0 | 100.0 % |
| `ttk/radiobutton.test` | ttk widgets | 8 | 8 | 0 | 0 | 0 | 100.0 % |
| `ttk/scrollbar.test` | ttk widgets | 6 | 6 | 0 | 0 | 0 | 100.0 % |
| `ttk/spinbox.test` | ttk widgets | 26 | 26 | 0 | 0 | 0 | 100.0 % |
| `ttk/treetags.test` | ttk widgets | 23 | 23 | 0 | 0 | 0 | 100.0 % |
| `ttk/treeview.test` | ttk widgets | 106 | 106 | 0 | 0 | 0 | 100.0 % |
| `ttk/ttk.test` | ttk widgets | 97 | 97 | 0 | 0 | 0 | 100.0 % |
| `ttk/validate.test` | ttk widgets | 26 | 26 | 0 | 0 | 0 | 100.0 % |
| `unixButton.test` | Buttons, scales, and other classic widgets | 7 | 7 | 0 | 0 | 0 | 100.0 % |
| `unixEmbed.test` | Window manager | 35 | 35 | 0 | 0 | 0 | 100.0 % |
| `unixMenu.test` | Menus | 122 | 122 | 0 | 0 | 0 | 100.0 % |
| `unixSelect.test` | Clipboard and selection | 19 | 19 | 0 | 0 | 0 | 100.0 % |
| `unixWm.test` | Window manager | 211 | 211 | 0 | 0 | 0 | 100.0 % |
| `util.test` | Core, options, and send | 12 | 12 | 0 | 0 | 0 | 100.0 % |
| `visual.test` | Core, options, and send | 14 | 14 | 0 | 0 | 0 | 100.0 % |
| `winMenu.test` | Menus | 2 | 2 | 0 | 0 | 0 | 100.0 % |
| `window.test` | Core, options, and send | 13 | 13 | 0 | 0 | 0 | 100.0 % |
| `winfo.test` | Core, options, and send | 65 | 65 | 0 | 0 | 0 | 100.0 % |
| `wm.test` | Window manager | 252 | 252 | 0 | 0 | 0 | 100.0 % |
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

## Tk 9.1.0

ztk runs the test suite of Tk 9.1.0 in Tcl 9.1 mode: 119 files with 12,159 tests, on the headless backend. The run is from 2026-12-11, at commit `e0f1b12f`. The results and the rule of the pass rate are the same as for Tk 8.6.16, but the result Skipped by wish too compares with real wish 9.1.0 (`tools/tksuite-wish91-tests.tsv`). 1,476 of the tests do not apply to ztk. Of the 10,683 tests that apply, 10,002 pass (93.6 %) and 681 are open.

| Tests | Count | Share of all tests |
|---|--:|--:|
| All tests | 12,159 | 100.0 % |
| Tests that apply | 10,683 | 87.9 % |
| Pass | 10,002 | 82.3 % |
| Open | 681 | 5.6 % |
| Do not apply | 1,476 | 12.1 % |

| Result | Tests |
|---|--:|
| Pass | 10,002 |
| Bug | 413 |
| Missing feature | 79 |
| Message differs | 189 |
| Tk internals | 637 |
| Other platform | 559 |
| Exact fonts | 129 |
| Skipped by wish too | 151 |

The table has the files of Tk 9.1.0 with an open test, with the lowest pass rate first.

| File | Apply | Pass | Bug | Missing feature | Message differs | Pass % |
|---|--:|--:|--:|--:|--:|--:|
| `ttk/toggleswitch.test` | 23 | 0 | 6 | 17 | 0 | 0.0 % |
| `systray.test` | 20 | 0 | 15 | 0 | 5 | 0.0 % |
| `pkgconfig.test` | 9 | 0 | 6 | 3 | 0 | 0.0 % |
| `attribtable.test` | 16 | 5 | 11 | 0 | 0 | 31.2 % |
| `packgrid.test` | 18 | 10 | 0 | 0 | 8 | 55.6 % |
| `event.test` | 32 | 18 | 14 | 0 | 0 | 56.2 % |
| `imgSVGnano.test` | 26 | 15 | 4 | 0 | 7 | 57.7 % |
| `fontchooser.test` | 19 | 12 | 7 | 0 | 0 | 63.2 % |
| `imgPNG.test` | 11 | 7 | 4 | 0 | 0 | 63.6 % |
| `ttk/treetags.test` | 32 | 21 | 8 | 0 | 3 | 65.6 % |
| `ttk/scrollbar.test` | 9 | 6 | 3 | 0 | 0 | 66.7 % |
| `busy.test` | 54 | 37 | 8 | 3 | 6 | 68.5 % |
| `place.test` | 54 | 41 | 1 | 0 | 12 | 75.9 % |
| `ttk/ttk.test` | 110 | 84 | 14 | 8 | 4 | 76.4 % |
| `ttk/progressbar.test` | 20 | 16 | 1 | 3 | 0 | 80.0 % |
| `ttk/image.test` | 5 | 4 | 0 | 0 | 1 | 80.0 % |
| `ttk/treeview.test` | 1,541 | 1,339 | 173 | 9 | 20 | 86.9 % |
| `canvMoveto.test` | 8 | 7 | 0 | 0 | 1 | 87.5 % |
| `cluster.test` | 73 | 64 | 0 | 9 | 0 | 87.7 % |
| `ttk/combobox.test` | 17 | 15 | 0 | 0 | 2 | 88.2 % |
| `canvas.test` | 160 | 143 | 10 | 2 | 5 | 89.4 % |
| `frame.test` | 186 | 168 | 5 | 8 | 5 | 90.3 % |
| `ttk/labelframe.test` | 21 | 19 | 0 | 0 | 2 | 90.5 % |
| `grid.test` | 202 | 183 | 5 | 0 | 14 | 90.6 % |
| `canvImg.test` | 11 | 10 | 0 | 0 | 1 | 90.9 % |
| `menuDraw.test` | 60 | 55 | 3 | 0 | 2 | 91.7 % |
| `textImage.test` | 25 | 23 | 2 | 0 | 0 | 92.0 % |
| `textTag.test` | 177 | 163 | 8 | 0 | 6 | 92.1 % |
| `ttk/notebook.test` | 64 | 59 | 1 | 1 | 3 | 92.2 % |
| `window.test` | 13 | 12 | 1 | 0 | 0 | 92.3 % |
| `wm.test` | 261 | 241 | 1 | 0 | 19 | 92.3 % |
| `message.test` | 53 | 49 | 1 | 0 | 3 | 92.5 % |
| `visual.test` | 15 | 14 | 0 | 1 | 0 | 93.3 % |
| `entry.test` | 271 | 254 | 7 | 8 | 2 | 93.7 % |
| `safe.test` | 16 | 15 | 1 | 0 | 0 | 93.8 % |
| `send.test` | 17 | 16 | 1 | 0 | 0 | 94.1 % |
| `scrollbar.test` | 137 | 129 | 6 | 0 | 2 | 94.2 % |
| `pack.test` | 198 | 187 | 3 | 0 | 8 | 94.4 % |
| `bind.test` | 550 | 525 | 25 | 0 | 0 | 95.5 % |
| `menubut.test` | 90 | 86 | 4 | 0 | 0 | 95.6 % |
| `spinbox.test` | 293 | 282 | 9 | 0 | 2 | 96.2 % |
| `ttk/spinbox.test` | 28 | 27 | 1 | 0 | 0 | 96.4 % |
| `button.test` | 400 | 386 | 4 | 7 | 3 | 96.5 % |
| `canvText.test` | 88 | 85 | 1 | 0 | 2 | 96.6 % |
| `listbox.test` | 344 | 333 | 6 | 0 | 5 | 96.8 % |
| `font.test` | 254 | 246 | 1 | 0 | 7 | 96.9 % |
| `panedwindow.test` | 425 | 412 | 4 | 0 | 9 | 96.9 % |
| `text.test` | 688 | 667 | 5 | 0 | 16 | 96.9 % |
| `textDisp.test` | 394 | 382 | 12 | 0 | 0 | 97.0 % |
| `unixFont.test` | 35 | 34 | 1 | 0 | 0 | 97.1 % |
| `unixWm.test` | 211 | 206 | 5 | 0 | 0 | 97.6 % |
| `option.test` | 105 | 103 | 2 | 0 | 0 | 98.1 % |
| `imgBmap.test` | 60 | 59 | 0 | 0 | 1 | 98.3 % |
| `scale.test` | 190 | 187 | 1 | 0 | 2 | 98.4 % |
| `filebox.test` | 98 | 97 | 1 | 0 | 0 | 99.0 % |
| `textWind.test` | 112 | 111 | 1 | 0 | 0 | 99.1 % |
| `menu.test` | 544 | 543 | 0 | 0 | 1 | 99.8 % |

## Run the suite again

The repository has no copy of the Tk tests. `tools/fetch-tk.tcl` downloads the tags `core-8-6-16` and `core-9-1-0`. Then run the commands below. `tools/tksuite.tcl -o` writes the date and the commit of the run in the head of `docs/dev/tksuite-files.tsv` and `docs/dev/tksuite9-files.tsv`, and this page reads them there.

```sh
tclsh tools/tksuite.tcl -j 8 -o docs/dev/tksuite-files.tsv -p docs/dev/tksuite-tests.tsv
tclsh tools/tksuite.tcl -tag core-9-1-0 -j 8 -o docs/dev/tksuite9-files.tsv -p docs/dev/tksuite9-tests.tsv
tclsh tools/tksuite-bucket.tcl -o docs/dev/tksuite-open.tsv
tclsh tools/tksuite-bucket.tcl -tag core-9-1-0 -o docs/dev/tksuite9-open.tsv
tclsh tools/tksuite-bucket.tcl --pages
```

`docs/dev/tksuite-tests.tsv` and `docs/dev/tksuite9-tests.tsv` have each test with its result, and `docs/dev/tksuite-open.tsv` and `docs/dev/tksuite9-open.tsv` give each open test its bucket and a reason.
