# Apps of the app tests

The scripts of `tests/apps` run these apps on ztk, from the pins of `tests/apps/pins.txt` (`docs/dev/apps.md`). The downloads are data: ztk has no code of them, and `tools/fetch-apps.tcl` runs no file of them. This page has the apps of #1103 and the library that one of them needs.

| App | Source | License | Use |
|---|---|---|---|
| danmaku.tcl | <https://gitlab.com/dbohdan/danmaku.tcl>, commit d8a2a1b | MIT (`LICENSE` of the repository) | `tests/apps/danmaku.tcl` plays level 1 with key events. |
| Featherweight | <https://github.com/dbohdan/featherweight>, tag v0.2.0; its page on the wiki is <https://wiki.tcl-lang.org/page/Featherweight> | MIT (the head of `featherweight.tcl`) | `tests/apps/featherweight.tcl` uses the chat window with no API key and no network. |
| Tiny Excel-like app in plain Tcl/Tk | <https://wiki.tcl-lang.org/page/Tiny+Excel%2Dlike+app+in+plain+Tcl%2FTk>, revision 52, code block 0 | The license of Tcl: the license page of the wiki puts the code of a page under it, unless the page says otherwise, and this page does not | `tests/apps/tinyexcel.tcl` types values and formulas into the cells. |
| Tcllib | <https://core.tcl-lang.org/tcllib>, release 2.0 from SourceForge | The license of Tcl (`license.terms`) | The packages `fileutil` and `sha256` of Featherweight. |

The code of the wiki page is the text of its first code block. `tools/wiki-code.tcl` drops the tags of the colors and turns the character entities back into characters.
