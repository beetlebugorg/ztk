# The coverage of ztk in each language

The Zig API (`src/api/`) has a form for each widget and command below that has "yes". The Go and Rust bindings are generated from it (`zig build bindings`), so they cover the same. The goal is all of ztk in each language (ztk#1547). `tools/api-parity.tcl report` (with `--allow file,channels,exec,webview`) writes this table again:

```sh
zig-out/bin/ztk --headless --exit-after-frames 1 --allow file,channels,exec,webview tools/api-parity.tcl report
```

CI runs `tools/api-parity.tcl check`. It fails when the count of missing widgets, options, or commands, or of tab groups of the docs with no example in a language, grows past `tools/api-parity.txt`.

## The table on 2026-12-07

| Widget | Zig | Go | Rust | Options in Zig, Go, and Rust |
|---|---|---|---|---|
| `frame` | yes | yes | yes | 5 of 16 |
| `label` | yes | yes | yes | 5 of 27 |
| `button` | yes | yes | yes | 5 of 32 |
| `checkbutton` | yes | yes | yes | 4 of 38 |
| `radiobutton` | yes | yes | yes | 5 of 37 |
| `entry` | yes | yes | yes | 5 of 35 |
| `spinbox` | yes | yes | yes | 9 of 46 |
| `scale` | yes | yes | yes | 10 of 30 |
| `scrollbar` | no | no | no | 0 of 18 |
| `listbox` | yes | yes | yes | 4 of 26 |
| `canvas` | no | no | no | 0 of 27 |
| `labelframe` | no | no | no | 0 of 21 |
| `message` | no | no | no | 0 of 18 |
| `panedwindow` | no | no | no | 0 of 18 |
| `menubutton` | no | no | no | 0 of 30 |
| `menu` | yes | yes | yes | 1 of 17 |
| `toplevel` | no | no | no | 0 of 19 |
| `text` | yes | yes | yes | 5 of 43 |
| `ttk::frame` | no | no | no | 0 of 9 |
| `ttk::label` | no | no | no | 0 of 20 |
| `ttk::button` | no | no | no | 0 of 14 |
| `ttk::checkbutton` | no | no | no | 0 of 16 |
| `ttk::radiobutton` | no | no | no | 0 of 15 |
| `ttk::entry` | no | no | no | 0 of 21 |
| `ttk::combobox` | no | no | no | 0 of 22 |
| `ttk::spinbox` | no | no | no | 0 of 26 |
| `ttk::scale` | no | no | no | 0 of 12 |
| `ttk::scrollbar` | no | no | no | 0 of 6 |
| `ttk::progressbar` | no | no | no | 0 of 11 |
| `ttk::separator` | no | no | no | 0 of 5 |
| `ttk::sizegrip` | no | no | no | 0 of 4 |
| `ttk::labelframe` | no | no | no | 0 of 13 |
| `ttk::notebook` | yes | yes | yes | 2 of 7 |
| `ttk::panedwindow` | no | no | no | 0 of 7 |
| `ttk::menubutton` | no | no | no | 0 of 14 |
| `ttk::treeview` | no | no | no | 0 of 13 |
| `ztk::terminal` | no | no | no | 0 of 17 |

Widgets: 12 of 37. Options: 60 of 750. Commands: 6 of 52.

Commands with no form in Zig, Go, or Rust: `bell`, `bind`, `bindtags`, `clipboard`, `event`, `focus`, `font`, `grab`, `image`, `lower`, `option`, `place`, `raise`, `selection`, `tk`, `tkwait`, `winfo`, `tk_chooseColor`, `tk_chooseDirectory`, `tk_getOpenFile`, `tk_getSaveFile`, `tk_messageBox`, `tk_popup`, `ttk::style`, `ztk::animate`, `ztk::class`, `ztk::clock`, `ztk::debug`, `ztk::dnd`, `ztk::flex`, `ztk::game`, `ztk::has`, `ztk::hotkey`, `ztk::inject`, `ztk::limit`, `ztk::photo`, `ztk::platform`, `ztk::recent`, `ztk::scene`, `ztk::snapshot`, `ztk::style`, `ztk::taskbar`, `ztk::toast`, `ztk::tooltip`, `ztk::tray`, `ztk::tree`.

Tab groups of the docs with no example in a language:

- docs/commands/accessible.md:47: no Go, Rust
- docs/other-languages/README.md:21: no Tcl, Zig
- docs/other-languages/README.md:89: no Tcl, Zig
- docs/other-languages/README.md:136: no Tcl, Zig
- docs/zig-api.md:215: no Tcl, Zig
- docs/zig-api.md:235: no Tcl, Zig
