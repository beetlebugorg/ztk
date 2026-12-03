# The pictures of the docs

The site build makes each picture that a headless run of ztk can make (ztk#831). The other pictures are stored files in `docs/site/shots/`, each with its maker in the table below.

## Pictures that the build makes

`tools/pictures.py` has the list: the examples, the states of `examples/platform-gallery.tcl` for the Linux pages, the snippet of the landing page, the widget shots of the pages (`<!-- widget: NAME; shot: SCRIPT -->`, [widget-pages.md](widget-pages.md)), the games of `docs/toys/`, the pictures of the game tutorials, and the observe panel.

- **The same bytes on each machine.** Each picture is a run of ztk on the headless backend with the CPU renderer, the built-in fonts, and no transitions. Two runs give the same bytes, and `tests/shots.sh` checks it.
- **A cache.** The key of a picture is the SHA-256 of the ztk program, the arguments, the script, and the files that the job reads. A new build of ztk makes each picture again; a build with no change makes none. The cache is `ZTK_PICTURE_CACHE`, or `ztk-pictures` in the cache folder of the user. CI keeps it with `actions/cache`, and `ZTK_PICTURE_PRUNE=1` removes the pictures that a run did not use.
- **Parallel.** The jobs run at the same time, one for each core.
- **Commands.** `tools/build-docs.py` makes them before it builds the pages. `tools/shots.sh [folder]` and `python3 -I tools/pictures.py [folder]` write them to a folder (`zig-out/pictures` by default).

A stored file with the name of a made picture fails the site build.

The pictures of the reference (`tools/ref-looks.tcl`) and the contact sheets are also made at each build of the site.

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
| `usecase-*` | `tests/usecases.sh shots`, and the outliner from its repository | Other programs |
| `i18n-*` | A window of the page Translations | No maker in the repository |
| `toy-tinmoon-clip.gif` | A recording of the game | An animation |
