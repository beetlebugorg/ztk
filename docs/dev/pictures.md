# The pictures of the docs

The site build makes each picture that a headless run of ztk can make (ztk#831). The other pictures are stored files in `docs/site/shots/`, each with its maker in the table below.

## Pictures that the build makes

`tools/pictures.py` has the list: the examples, the states of `examples/platform-gallery.tcl` for the Linux pages, the snippet of the landing page, the widget shots of the pages (`<!-- widget: NAME; shot: SCRIPT -->`, [widget-pages.md](widget-pages.md)), the games of `docs/toys/`, the pictures of the game tutorials, and the observe panel.

- **The same bytes on each machine.** Each picture is a run of ztk on the headless backend with the CPU renderer, the built-in fonts, and no transitions. Two runs give the same bytes, and `tests/shots.sh` checks it.
- **A cache.** The key of a picture is the SHA-256 of the ztk program, the arguments, the script, and the files that the job reads. A new build of ztk makes each picture again; a build with no change makes none. The cache is `ZTK_PICTURE_CACHE`, or `ztk-pictures` in the cache folder of the user. CI keeps it with `actions/cache`, and `ZTK_PICTURE_PRUNE=1` removes the pictures that a run did not use.
- **Parallel.** The jobs run at the same time, one for each core.
- **Commands.** `tools/site-prepare.tcl` makes them before `tools/site.tcl` builds the pages. `tools/shots.sh [folder]` and `python3 -I tools/pictures.py [folder]` write them to a folder (`zig-out/pictures` by default).

A stored file with the name of a made picture fails the site build.

The pictures of the reference (`tools/ref-looks.tcl`) and the contact sheets are also made at each build of the site. The pictures `theme-NAME-SCHEME.png` of the page Themes are `examples/theme-gallery.tcl` in each theme of `ztk::style themes`, from `tools/site-prepare.tcl`.

## The samples of the widgets

Each widget of the reference, and each menu and dialog that a headless run can show, has a sample script in `docs/samples/NAME.tcl`. NAME is the slug of its reference page, such as `ttk-button` or `tk_messageBox`. The sample shows what the widget does: a text widget has tags, an image, an embedded window, a selection, and the insert cursor; a menu button has its menu open.

`tools/samples.tcl` draws each sample in each look of ztk, light and dark, into `OUT/NAME/LOOK-SCHEME.png`:

| Look | Flags of ztk | Scale |
|---|---|---|
| `linux` | none: the look of ztk on Linux | 2 |
| `windows` | `--look windows`: the Fluent look | 2 |
| `macos` | `--look macos`: the Aqua look | 2 |
| `mobile` | `--touch`: a touch screen, as on iOS and Android, which have the same look | 3 |

```sh
zig-out/bin/ztk --headless --allow exec,file,channels,event,interp tools/samples.tcl zig-out/samples -repeat
```

- **The first lines of a sample.** `# size: WxH` is the size of `.` in logical pixels (280x180 by default). `# dialog: 1` takes the picture of the newest toplevel after 500 ms with `ztk::snapshot`, for a dialog such as `tk_messageBox`. The file dialogs are the ones that ztk draws (`ZTK_FILE_DIALOGS=0`), and they show the fixed folder of `fakefs` in `tools/samples.tcl` (the variable `::ztk::dialog::fakefs` of `src/library/dialogs.tcl`) with the times in UTC, so their pictures are the same on each machine. Otherwise the picture is the whole window with its popups, such as an open menu, after 10 frames.
- **The check.** Each widget of the reference (the folders of `tools/refdoc.tcl looks`) must have a sample, and each sample must have its picture in each look and each scheme. A missing sample or picture fails the run. With `-repeat`, a second run must give the same bytes. CI runs the command in the job "Docs build".
- **The use.** The contact sheet of each page of the widget reference shows the samples below the name (the plugin of the ztk site of Flight Manual). The search panel shows the sample of a widget in the look of the query, and in the mobile look on a narrow screen (`docs/site/search-ext.tcl`).
- **No sample yet.** `tk_getOpenFile`, `tk_getSaveFile`, and `tk_chooseDirectory` give a result at once on the headless backend, with no window, so they have no sample.

## Stored pictures

| Files | Maker | Why the build does not make them |
|---|---|---|
| `ios-*` | `tests/ios-native.sh`, and the gallery on the Simulator ([platform-shots.md](platform-shots.md)) | A Simulator of macOS |
| `android-*` | `tests/android-native.sh`, and the gallery on the emulator | An Android emulator |
| `macos-*`, `windows-*` | A real window on each system ([platform-shots.md](platform-shots.md)) | The real window frame and the fonts of the system |
| `linux-csd-*` | `tests/wayland-csd.sh ZTK shots` | A weston server |
| `linux-fonts-*` | A real window | The installed fonts |
| `app-*` | `tests/bundle-backends.sh` | Each app (tkcon, Python, and others) |
| `debug-*` | `tests/debug-examples.sh` | It is the output of the debugging tools |
| `hero-*`, `desk-*` | `tools/hero.py`, from stored and made pictures | It needs the stored pictures of the phone and the desktops |
| `polyglot-*` | `tests/polyglot.sh shots` | A Go program with a Rust library, which the build does not compile |
| `usecase-*` | `tests/usecases.sh shots`, and the outliner from its repository | Other programs |
| `i18n-*` | A window of the page Translations | No maker in the repository |
| `widget-game-*` | `tests/game.sh ZTK shots` | `docs/game-loop.md` is not a page of `WIDGET_PAGES` of `tools/pictures.py`, and its game has a `game view`, which a headless screenshot does not draw at scale 2 |
| `toy-tinmoon-clip.gif` | A recording of the game | An animation |
