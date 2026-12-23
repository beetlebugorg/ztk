# Tk

ztk is a new implementation of the script commands of Tk. It has no code of Tk.

## The manual pages and the behavior

Tk, John Ousterhout and the Tcl Core Team. https://www.tcl-lang.org/ and https://github.com/tcltk/tk, tag `core-8-6-16`.

**License:** Tcl/Tk License (BSD style). The terms are in [`licenses/tk-license.txt`](../../licenses/tk-license.txt).

**How ztk uses it:** the manual pages `doc/*.n` define the commands, the options, the algorithms of the geometry managers, and the rules of `bind`. The authors run `wish` 8.6.16 to get the exact results and error messages. The authors read the C source of Tk only for a rule that the tests and the manual pages leave open, and the sections below name each file and function that they read. They copy no code and no default binding script.

## Tk 9.1: the manual pages and the test results

Tk 9.1.0, the Tcl Core Team. https://www.tcl-lang.org/man/tcl9.1/TkCmd/ and the source release `tk9.1.0`.

**License:** Tcl/Tk License (BSD style). The terms are in [`licenses/tk-license.txt`](../../licenses/tk-license.txt).

**How ztk uses it:** the parts of Tk 9 that ztk has (`<TouchpadScroll>` and its `%D`, `tk::PreciseScrollDeltas`, `canvas rotate`) follow the manual pages of 9.1 (`bind.n`, `canvas.n`) and the results that the test files of 9.1 record for `wish` (`tests/canvas.test`, canvas-21 and canvas-22). No build of `wish` 9.1 runs here yet. The C source and the library scripts of 9.1 are no source for ztk: `tk::PreciseScrollDeltas` came in once from `library/tk.tcl` of 9.1, and a new body from the text of `bind.n` replaced it.

## The test files

The `tests/*.test` and `tests/ttk/*.test` files of the Tk source. https://github.com/tcltk/tk/tree/core-8-6-16/tests

**License:** Tcl/Tk License (BSD style). The terms are in [`licenses/tk-license.txt`](../../licenses/tk-license.txt).

**How ztk uses it:** the test files measure compatibility. The repository has no copy of them. `tools/fetch-tk.tcl` downloads a release into an ignored folder. `tools/tk-count.tcl`, `tools/tk-introspect.tcl`, and `tools/tk-run.tcl` made the counts in [The size of Tk](../dev/tk-size.md). `tools/tksuite.tcl` runs the test files of 8.6.16 on ztk with `tools/tktest.tcl`, a small stand-in for the tcltest package that follows `tools/tcltest.tcl` of ztcl (BSD-2-Clause). The results are in `docs/dev/tksuite-files.tsv` and `docs/dev/tksuite-tests.tsv`, and the counts of a real `wish` 8.6.16 are in `tools/tksuite-wish.tsv`, with the result of each test in `tools/tksuite-wish-tests.tsv`. `tools/tksuite-bucket.tcl` gives each test that does not pass on ztk a bucket (`docs/dev/tksuite-open.tsv`).

## The themed tree view: ttkTreeview.c

Tk, `generic/ttk/ttkTreeview.c` at the tag `core-8-6-16`. https://github.com/tcltk/tk/blob/core-8-6-16/generic/ttk/ttkTreeview.c

**License:** Tcl/Tk License (BSD style). The terms are in [`licenses/tk-license.txt`](../../licenses/tk-license.txt).

**How it is used:** `src/ttk/treeview.zig` follows the rules of these functions with its own code, and names each one in a comment. `GetColumn` gives the check of a column number and the message `Column index N out of bounds`. `TreeviewColumnCommand` gives the change of the size with `-stretch` (`RecomputeSlack`, `ResizeColumns`). `TreeviewSelectionCommand` gives the order of the checks of the count of words and of the operation. `TreeviewDeleteCommand` and `TreeviewDetachCommand` refuse the root item. `TreeviewIdentifyCommand` reads a screen distance. `TreeviewInitialize` and `TreeviewGetLayout` read `-rowheight` and `-indent` of the style.

## Tables of names

The key symbol names and numbers (`keysyms.n`), the color names and values (`colors.n`), and the event types and `%` fields (`bind.n`).

**License:** Tcl/Tk License (BSD style). The terms are in [`licenses/tk-license.txt`](../../licenses/tk-license.txt).

**How ztk uses it:** ztk has its own tables with the same names and values, because a script uses these names. Stage 1 has a small part of each table.

## The Tcl interpreter

ztcl. https://github.com/beetlebugorg/ztcl

**License:** BSD-2-Clause

**How ztk uses it:** ztk registers its commands in a ztcl interpreter. The docs of ztk follow the form of the docs of ztcl. `WRITING.md` and `AGENTS.md` are adapted from ztcl.

## The grid algorithm

The section "THE GRID ALGORITHM" of `doc/grid.n` gives the three steps and the rules for weights, uniform groups, and the minimum size. The page leaves open the rounding of space and the order of spans, and the runs of `wish` 8.6.16 did not fit a simpler model, so the solver follows the functions `ResolveConstraints` and `AdjustOffsets` of `tkGrid.c` (the table below). The pad of an empty line comes from runs of `wish` and from `tools/oracle-grid.tcl`.

## The spinbox step and the -values check

The step of a `ttk::spinbox` from a text that its list lacks follows the procs `ttk::spinbox::Spin` and `Adjust` of `library/ttk/spinbox.tcl`: up gives the first item, down the last. The classic spinbox keeps its index and steps it, as `SpinboxInvoke` of `generic/tkEntry.c` does. The check of `-values` before the other options, with the old list put back on an error, follows `SpinboxConfigure` of `generic/ttk/ttkEntry.c`. The cases are in `src/tests/spinbox.zig`.

## The text widget

The section "INDICES" of `doc/text.n` gives the forms of an index and its modifiers, and the sections on marks and on `delete` give the gravity of a mark and the rule for the last newline. The prefixes that a modifier accepts, the base of the line numbers, and the messages come from runs of `wish` 8.6.16. The cases are in `src/tests/textw.zig` and `src/text_widget/index.zig`. The authors did not read `tkTextIndex.c`. Of `tkText.c` they read only the two functions that [the section on the window of a widget](#the-window-of-a-widget-and-event-generate-1105) names.

## The arrowheads and the indices of a canvas line

The section on line items of `doc/canvas.n` defines `-arrowshape` by three distances. The points of the head, the new end of the line, and the boxes come from the points that `.c postscript` and `.c bbox` of `wish` 8.6 give, which also show 0.001 more on each distance; `src/tests/canvas.zig` keeps those results. The index `@x,y` of a line or a polygon (the section INDICES) is the nearest point, the earlier one on a tie, from runs of `wish` 8.6. A first version of `arrowPoly` and of the `@x,y` index followed the C code of Tk; #983 wrote them again without it.

## The clones of a menu

The section on clones of `doc/menu.n` and the tests of `menu.test` give the sharing of options and entries. The list of instances of a master, the same index for each instance, and the bind tags of a clone follow the C code of Tk at `core-8-6-16`: `tkMenu.c` (`CloneMenu`, `MenuAddOrInsert`, `ConfigureMenu`, `ConfigureMenuEntry`, and `DeleteMenuCloneEntries`). The code here writes the same rules in its own structure, with one list of clones for the first master. It does not copy the code.

## tk busy, bell, and -visual

The tests of `busy.test`, `bell.test`, and `visual.test` give the messages but not the order of the checks, the name and class of the cover of a busy window, or how a class word of a visual ends. These come from the C code of Tk at `core-8-6-16`: `tkBusy.c` (`Tk_BusyObjCmd`), `tkCmds.c` (`Tk_BellObjCmd`), and `tkVisual.c` (`Tk_GetVisual`). ztk writes the same rules in Tcl and Zig; it does not copy the code.

## Photo and bitmap images, and pack

The tests of `imgPhoto.test`, `imgPPM.test`, `imgBmap.test`, and `pack.test` give one result for each case, but not the order of the checks, the words of an XBM file that a reader takes, the place of a GIF frame on its logical screen, or the rule for a packed window that a call gives no place. These come from the C code of Tk at `core-8-6-16`, with no code copied: `tkImgPhoto.c` (`ParseSubcommandOptions`, `ImgPhotoCmd`, `ImgPhotoConfigureModel`, `MatchFileFormat`, `MatchStringFormat`, `GetExtension`), `tkImgGIF.c` (`FileReadGIF`), `tkImgPPM.c` (`ReadPPMFileHeader`), `tkImgBmap.c` (`TkGetBitmapData`, `NextBitmapWord`, `ImgBmapConfigureModel`, `ImgBmapConfigureInstance`), and `tkPack.c` (`PackObjCmd`, `ConfigureContent`). Each place in ztk names the file and the function in a comment.

## The C source read for the fixes of the Tk suite (December 2026)

For some fixes of the Tk suite, the authors read functions of the C source of Tk 8.6.16, tag `core-8-6-16`, before the rule that the C source is a last resort. No code was copied: ztk has its own structure, and each function below has a comment in ztk with the file and the name of the function. The test files give the results that a test checks, but not each rule behind them, such as the sizes that a layout adds or the order of the checks of an option. Today the rules come from runs of `wish` 8.6.16 first.

| Tk file and function | What ztk took | ztk |
|---|---|---|
| `generic/tkGrid.c`: `ResolveConstraints`, `AdjustOffsets` | The least and most end of each line, the share of space by weight a part at a time, and the shrink in rounds | `src/grid.zig` |
| `library/ttk/combobox.tcl`: `Post`, `Unpost`, `PopdownWindow`, `ConfigureListbox`, `PlacePopdown`, `LBSelected` and the other procs, the bindings of `ComboboxListbox` and `ComboboxPopdown` | The popdown window of a `ttk::combobox` in the themes of Tk | `src/library/combobox.tcl` |
| The prolog of `.c postscript` in wish 8.6.16 (`DrawText`, `ISOEncode`, `AdjustColor`, `StippleFill`, `TkPhotoColor`, and the others), copied from its output | The prolog of the page in the form of Tk | `src/canvas/tkps-prolog.ps` |
| `generic/ttk/ttkLayout.c`: `Ttk_ParseLayoutTemplate`, `Ttk_NodeSize`, `Ttk_NodeListSize` | The options and errors of a layout, and the sums of the sizes of its nodes by side | `src/ttk/layoutsize.zig` (#2045) |
| `macosx/tkMacOSXDialog.c`: `FontchooserConfigureCmd` | The order of the options of `tk fontchooser configure` and its errors | `src/library/tk.tcl` (#2050) |
| `library/systray.tcl` of Tk 9.1: `create`, `configure`, `destroy`, `exists`, `_check_options`, and `sysnotify` | The checks of the arguments, the messages, and the error codes of `tk systray` and `tk sysnotify` | `src/library/tk.tcl` (#1065) |
| `generic/ttk/ttkTreeview.c` of Tk 9.1: `TreeviewDoLayout`, `PickupSlack`, `DepositSlack`, `DistributeWidth`, `ShoveLeft`, `ShoveRight`, `ResizeColumns`, `RecomputeSlack`, `DragColumn`, `TreeviewDragCommand`, `TreeviewDropCommand`; `ConfigureColumn` of Tk 8.6.16 | The slack of the widths of the columns of a tree view, `drag` and `drop`, and the title rows and columns that do not scroll | `src/ttk/treeview.zig` (#1851) |
| `generic/tkPointer.c` of Tk 9.1: `GenerateEnterLeave`, `TkPointerDeadWindow` | The windows and the details of `<Enter>` and `<Leave>`, and the crossing from a deleted window | `src/dispatch.zig` (#1851) |
| `generic/tkCmds.c` of Tk 9.1: `AttribtableCmd`, `AttribTableProc` | The subcommands, the checks of the arguments, and the messages of `tk attribtable` and of its tables | `src/attribtable.zig` (#1851) |
| `generic/tkPkgConfig.c` of Tk 9.1: the keys of `cfg`; `generic/tclPkgConfig.c` of Tcl 9.1: `Tcl_PkgConfigObjCmd` | The keys and the messages of `tk::pkgconfig` | `src/pkgconfig.zig` (#1851) |
| `generic/tkOption.c` of Tk 9.1: `AddFromString` | The escapes of a value of an option file | `src/optiondb.zig` (#1851) |
| `generic/tkText.c` of Tk 9.1: `TextPushUndoAction`, `TextEditUndo`; `library/text.tcl` of Tk 9.1: `::tk::TextUndoRedoProcessMarks` | The marks of each step of an undo and the ranges that `edit undo` and `edit redo` give | `src/widgets/text.zig`, `src/library/tk.tcl` (#1851) |
| `library/ttk/treeview.tcl` of Tk 9.1: the bindings, `KeyNav`, `PageNav`, `GetCurrentCell`, `SelectOp`, `BrowseTo`, `ExtendTo`, `InvokeItem`, `OpenItem`, `CloseItem`, `SelectionSet`, `MouseSelect`, `DoubleClick`, `Select.press`, `Select.drag` | What each key, click, and drag does to the focus, the anchor, and the selection in each `-selectmode` and `-selecttype` | `src/ttk/treeview_nav.zig` (#2523) |
| `generic/ttk/ttkProgress.c` of Tk 9.1: `ProgressbarOptionSpecs`, `ProgressbarSize`, the layout `HorizontalProgressbarLayout`; `generic/tkConfig.c` of Tk 9.1: the messages of an option that takes an empty value | The text options of `ttk::progressbar`, their defaults, the height of a bar with a text, and the messages | `src/ttk/range.zig`, `src/options.zig` (#1851) |
| `generic/tkPanedWindow.c` of Tk 9.1: `paneOptionSpecs` | The pane options that keep their text | `src/widgets/paned.zig` (#1851) |
| `generic/tkCanvText.c` of Tk 9.1: `GetTextIndex` | The indices of a text item of a canvas | `src/canvas/textedit.zig` (#1851) |
| `generic/tkCanvas.c` of Tk 9.1: `CanvasSetOrigin` | The origin of a canvas with a scroll region that fits in the window | `src/canvas/view.zig` (#1851) |
| `library/iconbadges.tcl` of Tk 9.1: `IconBadge` | The badges that `wm iconbadge` accepts and the message of a bad one | `src/wm.zig`, `src/taskbar.zig` (#1065) |
| `generic/ttk/ttkFrame.c`: `LabelframePlaceContent`, `RaiseLabelWidget`, `LabelframeConfigure`; `generic/ttk/ttkManager.c`: `Ttk_Maintainable` | The label widget of a labelframe as managed content, its place in the stacking order, and the check of `-labelwidget` | `src/widgets/labelframe.zig`, `src/options.zig` |
| `generic/tkPlace.c`: `ConfigureContent`; `generic/tkPack.c`: `PackAfter`; `generic/tkGrid.c`: `ConfigureContent`; `generic/tkInt.h`: `TkGetContainer` | The chain of containers that the check of a management loop walks for `place`, `pack`, and `grid`: the container of `-in`, or else the parent, up to a toplevel | `src/layout.zig` (`wouldLoop`), `src/tests/pack.zig` |
| `generic/tkFrame.c`: `ComputeFrameGeometry` | The border of a labelframe beside its label widget, from the size of the label widget | `src/widgets/labelframe.zig` |
| `unix/tkUnixEmbed.c`: `TkpUseWindow`; `generic/tkFrame.c`: `CreateFrame` | The checks of the window of `-use` and their order | `src/widgets/frame.zig` |
| `generic/ttk/ttkNotebook.c`: `FindTabIndex`, `GetTabIndex`, `NotebookInsertCommand`, `SelectTab`; `generic/ttk/ttkManager.c`: `Ttk_GetContentIndexFromObj`, `Ttk_PlaceContent` | The forms of a tab index and their errors, `insert` with an index, and the page that `select` maps at once | `src/ttk/notebook.zig` |
| `generic/tkTextMark.c`: `TkTextSetMark`; `generic/tkTextDisp.c`: `TextChanged`, `FindDLine`, `IsStartOfNotMergedLine` | The display lines that a move of the insert mark frees for a new layout, and the next display line that a later change in a freed one finds | `src/widgets/textdebug.zig` (`freeChanged`) |
| `generic/tkTextTag.c`: the subcommand `add`; `generic/tkTextDisp.c`: `TextRedrawTag` | The redisplay with nothing to draw when a tag of the layout starts or ends in the range of `tag add` up to its end | `src/widgets/texttag.zig` (`changeRanges`) |

The last two rows were read after the rule: the tests textDisp-8.12 and textDisp-9.11 of `textDisp.test` give results that no rule from the tests and the manual page of `text` explains.
## ttk widget checks at construction and configure

The tests of `ttk/ttk.test` give the messages. The order of the checks and the `errorCode` values come from the C code of Tk at `core-8-6-16`. `ttkWidget.c` (`TtkWidgetConstructorObjCmd`, `TtkWidgetConfigureCommand`) gives the error "widget has been destroyed" and the failure of the option database. `ttkLayout.c` (`Ttk_CreateLayout`) gives "Layout NAME not found" with the code `TTK LOOKUP LAYOUT`. `ttkTrace.c` (`Ttk_TraceVariable`, `VarTraceProc`) gives the trace for unset, which adds itself again on `TCL_TRACE_DESTROYED`. `ttkButton.c` (`BasePostConfigure`, `TextVariableChanged`) gives an empty text for a missing variable, and `CheckbuttonInvokeCommand` gives the empty error after a deleted widget. `ttkTheme.c` (`Ttk_QueryStyle`) reads a setting in the style of a widget, in its parent styles, then in `.`. `tkButton.c` (`ButtonVarProc`) sets a variable with the name that the script gave. ztk writes the same rules in Zig; it does not copy the code.
## The combobox

The command `current` of `ttk::combobox` follows `ComboboxCurrentCommand` in `generic/ttk/ttkEntry.c` of Tk 8.6.16: the name `end`, or a unique prefix of it, is the last index; an empty list gives `index "end" out of range`; the codes are `TTK COMBOBOX IDX_VALUE` and `TTK COMBOBOX IDX_RANGE`. The option `-values` is checked as a list when it is set, as Tk does with `Tcl_ListObjLength`; a bad text leaves the old value.
## panedwindow

The pane order, the `-after` and `-before` options, the check of a duplicate window in `add`, the error code `TK PANEDWINDOW UNMANAGED`, and the hit test of `identify` follow the C code of Tk at `core-8-6-16`: `tkPanedWindow.c` (`ConfigurePanes`, `Unlink`, and `PanedWindowIdentifyCoords`). ztk writes the same rules in Zig; it does not copy the code.
## ttk::scale set and configure when a trace destroys the widget

The test `scale-1.0` of `ttk/scrollbar.test` shows that `ttk::scale set` fails when a trace on the variable destroys the widget. The order of the steps follows `generic/ttk/ttkScale.c` at `core-8-6-16`: `ScaleSetCommand` always writes the variable, also for an equal value, then checks `WidgetDestroyed` and returns TCL_ERROR with the result unchanged. `ScalePostConfigure` has the same check after a configure. ztk writes the same rules in Zig; it does not copy the code.
## ttk::style element create image

The test `image-1.1` of `ttk/image.test` gives one message. The order of the checks, the messages, and the error codes of the other cases come from the C code of Tk at `core-8-6-16`: `ttkImage.c` (`Ttk_CreateImageElement`, `TtkGetImageSpecEx`), `ttkState.c` (`StateSpecSetFromAny`), and `tkImage.c` (`Tk_GetImage`). ztk writes the same rules in Zig; it does not copy the code.
A menubar clone in ztk has no tearoff entry, so `.b index end` is one less than in Tk 8.6.16. The shift of the index follows the rule of `tearoffWanted`.
## Classic button options

The tests of `button.test` give the messages. The rules behind them come from the C code of Tk at `core-8-6-16`; the code of the project writes the same rules in its own structure. `tkButton.c` (`ConfigureButton`): the size options are screen distances with an image or a bitmap and integers without, and each configure checks them after all options are read, with the line `(processing -width option)`. `ButtonTextVarProc` and `ButtonVarProc` make the variable again after an unset, unless the interp is torn down. `tkConfig.c` (`Tk_SetOptions`, `Tk_InitOptions`): an option error adds `(processing "WORD" option)` with the word as typed, and a bad option database value fails the creation. `tkUnixButton.c` (`TkpComputeButtonGeometry`): the space of the indicator of a check or a radio button.
## ttk::panedwindow: the map state, the request, and the sash size

Three rules of `ttk::panedwindow` come from the C code of Tk at `core-8-6-16`. `ttkManager.c` (`ManagerEventHandler`) unmaps each content window when its container unmaps, and maps it again on the map of the container. `ttkPanedwindow.c` (`PaneRequest`) changes the request of a pane only while the pane is not mapped. `ttkPanedwindow.c` (`PanedPostConfigure` and `PlaceSashes`) places the sashes again when `-width` or `-height` changes, also while the widget is not mapped. The Zig code (`src/layout.zig` `unmapForgotten`, `src/widgets/paned.zig`) writes the same rules. It does not copy the code.
## listbox.c: the rules of the listbox

Tk, the Tcl Core Team. https://github.com/tcltk/tk, tag `core-8-6-16`, file `generic/tkListbox.c`.

**License:** Tcl/Tk License (BSD style). The terms are in [`licenses/tk-license.txt`](../../licenses/tk-license.txt).

**How ztk uses it:** `src/widgets/listbox.zig` and `applyEx` of `src/options.zig` write the same rules in the structure of ztk, with no copied code. The comments name the function of Tk for each rule: the restore of the old options and the second `ConfigureListbox` after a failed configure (`Tk_RestoreSavedOptions`), the top row after `ListboxInsertSubCmd` and `ListboxDeleteSubCmd`, the ignored error of the variable in those two commands, the reset of the variable and the message "invalid listvar value" (`ListboxListVarProc`), the messages of a bad `-listvariable` (`ConfigureListbox`), the clear of the rows when PRIMARY is lost (`ListboxLostSelection`), the whole rows in the view (`ListboxUpdateVScrollbar`), the prefix of the `selection` option, and the integer of `xview` (`ListboxXviewSubCmd`).
## pack: keep the place, forget, and the toplevel size

The rule that `pack` keeps the place of a packed window with no `-after`, `-before`, or `-in`, or with itself as the reference, follows the C code of Tk at `core-8-6-16`: `tkPack.c` (`ConfigureContent`, the test of `positionGiven` and of `prevPtr == contentPtr`). The skip of a missing window in `pack forget` and the error code `TK VALUE WINDOW_PATH` of a bad argument follow `Tk_PackObjCmd` in the same file. The size of a toplevel after a change of `-width` or `-height` follows `ConfigureToplevel` in `tkWindow.c` and `Tk_GeometryRequest`. The rules are written again in Zig, with no copy of the C code.
## Frames, toplevels, and labelframes

The sizes and the map of `frame`, `toplevel`, and `labelframe` follow the C code of Tk at `core-8-6-16`, `generic/tkFrame.c`. `TkCreateFrame` gives the pre-scan of `-class` with its abbreviations, the first request of 200 by 200 of a toplevel, and the map of a new toplevel at idle time. `FrameWorldChanged` gives the size of the title (LABELSPACING), the inner border, the least request of a labelframe, and the rule that a size of 0 by 0 makes no request. `ComputeFrameGeometry` gives the place of the title (LABELMARGIN). The error code `TK DISPLAY CONNECT` of a bad `-screen` comes from `GetScreen` of `generic/tkWindow.c`. The code of this project writes the same rules in Zig; it does not copy the C code.
The rules of `font` come from the C code of Tk at `core-8-6-16`: `tkFont.c` (`TkFontObjCmd`, case `FONT_ACTUAL` and `FONT_MEASURE`; `ParseFontNameObj`; `TkFontParseXLFD`; `TkFontGetAliasList`) and `tkCmds.c` (`TkGetDisplayOf`). The tests of `font.test` give the results but not the order in which `font actual` reads its option, `--`, and char; the rules of a name of X (the fields in lower case, the shift of a number in the add-style field, the size in tenths of a point that counts as pixels, and the weight and slant words); or the cut of `-displayof` to 2 characters. ztk writes the same rules in Zig; it does not copy the code.

## The parts of a selection for another app

`unixSelect.test` 1.4 gives the offsets and the counts that the handler of a selection gets when a value of more than 4000 bytes goes to another app, but not the rule behind them. The rule comes from the C code of Tk at `core-8-6-16`, with no code copied: `generic/tkSelect.c` (`HandleTclCommand`). The offset is in characters and the count in bytes, and a character that the end of a part cuts goes at the start of the next part. `::ztk::priv::sel::Chunks` in `src/library/tk.tcl` names the function.

## The line heights of a text before sync

`text.test` 11a.12 gives the fractions of `yview` before and after `sync`, but not the height that a changed line has before its layout. The rule comes from the C code of Tk at `core-8-6-16`, with no code copied: `generic/tkTextBTree.c` (`TkBTreeInsertChars` gives a new line the pixel height of the line that it splits, and `TkBTreeDeleteIndexRange` keeps the height of the first line) and `generic/tkTextDisp.c` (`TkTextUpdateLineMetrics` and `AsyncUpdateLineMetrics` give the real heights in idle calls). `src/widgets/textview.zig` writes the same rule in Zig.

## The window of a widget and event generate (#1105)

`wish` 8.6.16 drops an event of `event generate` for a frame that was never mapped (#1105), but `spinbox.test` 4.0 and `text.test` 27.19 give an event to a `ttk::spinbox` and a `text` that were never mapped. The tests do not say which widgets have a window before their first map. The rule comes from the C code of Tk at `core-8-6-16`, with no code copied: the calls of `Tk_MakeWindowExist` in `generic/ttk/ttkWidget.c` (the constructor of each ttk widget), `generic/tkText.c` (`GenerateModifiedEvent` and `GenerateUndoStackEvent`), `generic/tkCmds.c` (`winfo id`), and `generic/tkGrab.c` (a grab). `Widget.has_window` in `src/widget.zig` has the rule, and the comment at each place that sets it names the file.
