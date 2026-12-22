# Famous Tcl/Tk apps on ztk

This page is the table of #222: well-known Tcl/Tk apps that run on ztcl and ztk. Each app has a pinned release and a script in `tests/apps` that drives it with `ztk::inject`, as a person does. `tests/famous-apps.sh` runs all the scripts, and the 6-hour full CI run runs it.

## How to run them

```sh
zig build
tclsh tools/fetch-apps.tcl          # the pinned releases into .apps-src/
tests/famous-apps.sh shots   # each app, with its PNG images in shots/
```

The program runs each app as `ztk --headless --windowingsystem x11 --allow package,clock,event,env,exec,interp`. The flag `--windowingsystem x11` is necessary: these apps test `tk windowingsystem` for `x11`, `win32`, or `aqua`.

The release archives and the code of a wiki page are data. `tools/fetch-apps.tcl` checks the SHA-256 of each archive (`tests/apps/pins.txt`), the SHA-256 of the extracted code of a wiki page, and the commit of a git tag, and runs no file of them. A wiki page that changes after its pinned revision fails the fetch, so the test does not change with it. git gui has no pin: its script runs the one of the installed git, and skips when it is not installed. gitk, git gui, and TkDiff have the GPL: the scripts only run them, and no code of them goes into ztk or ztcl.

## The table

| App | Version | Launches | Main flows in the script | Status | Gaps |
|---|---|---|---|---|---|
| Tk widget demo | 8.6.16 | Yes | A click on each of the 60 demo lines opens its demo window with no error, except the known gaps. | Works with gaps | #249 text peers, #250 Tk in a child interpreter, #251 canvas bitmaps from a file, #252 hscale and vscale |
| tkcon | 2.5 | Yes | Type `expr`, `set`, an unknown command, and Up for the history; the console shows each result. | Works | |
| BWidget demo | 1.10.1 | Yes | A click on each of the 6 notebook tabs shows its page; typing into an entry; a click on a button. | Works | |
| Tablelist demos | 7.12 | Yes | dirViewer, styles, embeddedWindows, config, browse, browseTree: a click selects a row, a click on a label sorts, a double click opens a folder. | Works | miscWidgets needs other packages (Iwidgets, combobox) |
| tklib | 0.9 | Yes | 19 Plotchart examples draw their charts; tooltip on a hover, ctext colors a typed keyword, datefield takes a typed date. | Works | |
| gitk | git 2.56.0 | Yes | The list shows three commits; a click on a commit shows its diff; the key Up selects the commit above. | Works | #258 snapshot after a long vwait |
| TkDiff | 5.7 | Yes | Two files show side by side with the grid of `wm grid`; the map shows the 3 differences; a resize redraws the map once; the key n moves to the next difference. Runs with `--tcl 8.6`. | Works | |
| git gui | 0.21 (git 2.56.1) | Yes | The lists show the changed files; a click on a name shows its diff, and its scrollbar shows the part of the view; a click on the icon stages the file; a typed message and Commit make the commit; Rescan finds a later change. Runs at Tcl 8.6 and 9.1. | Works | |
| danmaku.tcl | commit d8a2a1b | Yes | Level 1 with key events: the field and the player, a held key Right moves the player, the patterns put 25 shots on the field by frame 220, and the panel shows the lives. The same state as wish at frame 220. | Works | |
| Featherweight | 0.2.0 | Yes | The chat, the debug log, and the input; `/model` changes the model in the title; `/eval` shows its result; a message with no API key shows in the chat with the error of the key. Needs Tcllib 2.0. | Works | |
| Tiny Excel-like app (Tcler's Wiki) | revision 52 | Yes | Typed values and the formulas =B1+B2 and =B3*2 compute; a new value changes them; a focus shows the formula again. | Works | |

## Comparison with wish 8.6.16

`wish` 8.6.16 is on the development machine. A screenshot of an app in `wish` comes from `xvfb-run wish` and `import -window`. The Tablelist demo dirViewer looks the same in both, apart from the fonts and the scrollbars of the modern theme. The other apps were compared by their behavior: the same results in the console of tkcon, the same commits and diffs in gitk, and the same pages in BWidget.

## What changed in ztk and ztcl for these apps

- ztk: the package Tk and `tk_version`; the commands `font`, `option` (the option database, a source of `ztk::debug why`), `selection` (inside the app), `bell`, `tk_optionMenu`, `tk_focusNext` and `tk_focusPrev` in Tcl, `event add`, `tk busy`, `tk fontchooser`, `tk appname`, and the helpers of the Tk library that apps call (`::tk::AmpMenuArgs`, `::tk::PlaceWindow`, `::ttk::cursor`, and others).
- ztk: GIF, PPM, and all PNG color types for photos; `image create bitmap`; photo `read` and `put` of image data; the color names of Tk; the other subcommands of `winfo` and `wm`; the options of `label`, `button`, and `frame` that were missing, with `-wraplength`; prefixes of subcommands, anchors, and menu entry types; `pack -in` and panes that are not children; the Visibility event; `tkwait visibility`; `fileevent` in the loop of ztk.
- ztk: the first text or listbox with `-setgrid 1` holds the grid of its toplevel, as in Tk, and `wm grid` reads it (#253). A canvas calls its scroll commands after a resize or a change of the view, and not after a change of an item (#253).
- ztcl: msgcat, `auto_path` and `pkgIndex.tcl`, `auto_load`, `history`, the free form and relative items of `clock scan`, `~` in paths, `open wb`, and global names of `interp alias`.

## Next

- The Tcl candidates of #222: the test suites of tcllib and tklib, TclHttpd, Wapp, tcltest.
- The apps with C packages after the C package loader of ztcl.
