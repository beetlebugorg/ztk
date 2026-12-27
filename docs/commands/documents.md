# `ztk::documents`

The controller of the documents of an app: it opens each file in a document of [`ztk::document`](document.md) with a window of its own, and takes the open requests of the system.

## Synopsis

```tcl
ztk::documents configure ?-option? ?VALUE -option VALUE ...?
ztk::documents cget -option
ztk::documents open ?PATH ...?
ztk::documents new ?TYPE?
ztk::documents list
ztk::documents current
ztk::documents find PATH
ztk::documents typeof PATH
ztk::documents closeall
ztk::documents recent ?add PATH | remove PATH | clear | menu MENU?
ztk::documents recover ?FILE?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-types` | list | | The document types of the app: a list of dicts with the keys of the document types of a project ([Projects](../projects.md#document-types)): `name`, `ext`, `mime`, `uti`, `icon`, and `role`. The controller reads `name`, `ext`, and `role`. |
| `-opencommand` | command | | Makes a document and its window for a file. ztk calls it with the path as the last argument. Its result is the name of the document; with no such result, ztk takes the last document that the command made. |
| `-newcommand` | command | | Makes a new document and its window. ztk calls it with the name of the type as the last argument. Its result is the same as for `-opencommand`. |
| `open ?PATH ...?` | subcommand | | Opens each file. A file that is open already raises the window of its document. Else ztk runs `-opencommand PATH`, then `NAME open PATH`. With no path, or an empty path, it asks with `tk_getOpenFile -multiple 1` and the types that the app opens. |
| `new ?TYPE?` | subcommand | | Runs `-newcommand TYPE`. The default type is the first type with the role `editor`. |
| `list` | subcommand | | Gives the names of the documents, in the order that they were made. |
| `current` | subcommand | | Gives the document of the window with the focus, or else the last document. |
| `find PATH` | subcommand | | Gives the document that has the file PATH. |
| `typeof PATH` | subcommand | | Gives the name of the type of PATH, from its extension. A type with the role `none` opens no file. |
| `closeall` | subcommand | | Runs `NAME close` on each document, which asks to save each modified document. Run it before the app quits. |
| `recent` | subcommand | | Gives the recent documents of the app, the newest first: at most 10 paths. |
| `recent add PATH` | subcommand | | Puts PATH first in the list. An open and a save of a document do it. |
| `recent remove PATH` | subcommand | | Takes PATH out of the list. |
| `recent clear` | subcommand | | Empties the list of the app, and the list of the system ([`ztk::recent`](recent.md)). |
| `recover` | subcommand | | Gives the recovery files of a run that crashed: a list of dicts with the keys `file`, the recovery file, and `path`, the path of its document or an empty string. The files of the documents of this run are not in the list. |
| `recover FILE` | subcommand | | Runs `-opencommand PATH` with the path of the recovery file FILE, or `-newcommand` for an untitled document, then reads FILE with `-read` of the new document. The document then has the path, is modified, and owns FILE: its next save deletes it. |
| `recent menu MENU` | subcommand | | Fills MENU with an entry for each recent document, which runs `ztk::documents open PATH`, then a separator and the entry Clear Menu. ztk fills it again at each change of the list. Two files with one name show their full paths. A tear-off entry stays. |

`open` compares the paths after `file normalize`. When `NAME open PATH` fails or gives 0, ztk deletes the document and its window, except `.`, and the error goes on.

The requests of the system go to `open`:

- The files of a double-click and of a drop on the icon of the app on macOS and iOS: ztk runs `ztk::documents open PATH` when the app has an `-opencommand` and no `::tk::mac::OpenDocument`. The event `<<OpenFile>>` on `.` comes too.
- The files on the command line, as Linux and Windows give them after a double-click: at the first idle time after the first `-opencommand`, ztk opens each word of `::argv` that is a file with the extension of a type.

The list of the recent documents keeps to the file `recent-documents.txt` in the data folder of the app (`tk appdata` on a desktop, the folder of the app on a phone), so it stays after the app quits. A save writes a temporary file and renames it. With no data folder, the list stays in memory for the run. An open and a save also put the file into the recent documents of the system when the platform has the list ([`ztk::recent`](recent.md)).

A document with `-autosave` ([`ztk::document`](document.md)) writes its recovery files to the folder `recovery` of the same data folder. A save and a clean close delete them, so the files that stay are those of a run that crashed. An app looks at the start:

```tcl
foreach r [ztk::documents recover] {
    ztk::documents recover [dict get $r file]
}
```

The bundle tells the system the types of the app from the key `documents` of the project ([Projects](../projects.md#document-types)), so give the same list to `-types`.

## Return value

`open` gives the names of the documents of the files, with no name for a cancel. `new` and `recover FILE` give the name of the new document. `closeall` gives 1 when each document can go, and 0 after a cancel. `find` and `typeof` give an empty string when there is no document or type. `configure` with no option gives a list of each option and its value.

## Errors

| Error | When |
|---|---|
| The error of `-opencommand`, `-newcommand`, or of `NAME open` | The command failed. ztk deletes the document of a failed open. |
| `no document type for "PATH"` | `open` of a file with no type that the app opens, when the app has types. |
| `no document type "TYPE"` | `new` with an unknown type. |
| `ztk::documents has no -opencommand` | `open` before an `-opencommand`. The same for `new` and `-newcommand`. |
| `-opencommand made no document` | The command gave no name of a document and made no document. |
| `bad role "X": must be editor, viewer, or none` | A type with a bad role. A bad type changes no option. |
| `a document type needs ext` | A type with no extension. |
| `unknown option "X": must be -types, -opencommand, or -newcommand` | An unknown option. |
| `"X" is not a menu` | `recent menu` with a widget that is not a menu. |
| `no recovery file "FILE"` | `recover` with a file that `recover` does not list. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes: the files of a double-click come on the command line. |
| macOS | Yes: the open-file events of the system. |
| Linux, Wayland | Yes: the files of a double-click come on the command line (`%F` of the desktop entry). |
| Linux, X11 | Yes |
| Web | Yes, with the file dialog. |
| iOS, Android | Yes: the open-file events of the system. |
| Headless | Yes: `ztk::inject . dialog` answers the file dialog. |

## Example

```tcl
# Notes: a text editor with a window for each file. Text and Markdown
# are the types that it edits; HTML is a type that it only exports.
ztk::documents configure -types {
    {name Text ext txt role editor}
    {name Markdown ext md role editor}
    {name HTML ext html role none}
} -opencommand newWindow -newcommand newWindow

set n 0
proc newWindow {args} {
    set w [toplevel .w[incr ::n]]
    text $w.t -undo 1 -width 50 -height 12
    pack $w.t -fill both -expand 1
    set doc [ztk::document create doc$::n -window $w -app Notes -type Text \
        -history $w.t -autosave 30 -defaultextension .txt \
        -read [list readFile $w.t] -write [list writeFile $w.t] \
        -new [list $w.t delete 1.0 end]]
    menu $w.m
    $w configure -menu $w.m
    menu $w.m.file -tearoff 0
    $w.m add cascade -label File -menu $w.m.file
    $w.m.file add command -label New -command {ztk::documents new}
    $w.m.file add command -label Open… -command {ztk::documents open}
    menu $w.m.file.recent -tearoff 0
    $w.m.file add cascade -label "Open Recent" -menu $w.m.file.recent
    ztk::documents recent menu $w.m.file.recent
    $w.m.file add separator
    $w.m.file add command -label Save -command [list $doc save]
    $w.m.file add command -label "Save As…" -command [list $doc saveas]
    $w.m.file add command -label "Export HTML…" -command [list $doc export HTML]
    $w.m.file add separator
    $w.m.file add command -label Close -command [list closeWindow $doc $w]
    return $doc
}

proc closeWindow {doc w} {
    if {[$doc close]} { destroy $w }
}

# -read and -write get the path, then the type of the document.
proc readFile {t path type} {
    set f [open $path]
    $t delete 1.0 end
    $t insert 1.0 [read $f]
    close $f
    $t edit reset
}
proc writeFile {t path type} {
    set text [$t get 1.0 end-1c]
    if {$type eq "HTML"} {
        set text "<pre>[string map {& &amp; < &lt; > &gt;} $text]</pre>\n"
    }
    set f [open $path w]
    puts -nonewline $f $text
    close $f
}

# The windows of a run that crashed come back modified; else a new window.
wm withdraw .
foreach r [ztk::documents recover] {
    ztk::documents recover [dict get $r file]
}
if {[llength [ztk::documents list]] == 0} { ztk::documents new }
puts [ztk::documents list]
```

A text editor with a window for each file. Text and Markdown are the types that it edits, and HTML a type that it only exports. The File menu of each window has New, Open, Open Recent, Save, Save As, Export, and Close. A save as `notes.md` changes the type of the document to Markdown, and `-read` and `-write` get the type after the path. At the start, the windows of a run that crashed come back.

The same controller in each language:

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
proc openWindow {path} {
    ztk::document create doc[incr ::n] -window [toplevel .d$::n] -app Sketch
}
set n 0
ztk::documents configure -types {{name Drawing ext skt role editor}} -opencommand openWindow
ztk::documents open /tmp/a.skt
```

<!-- tab: Zig -->

```zig
const Maker = struct {
    ui: *ztk.Ui,
    n: u32 = 0,
    fn open(m: *Maker, _: ztk.Data) void {
        m.n += 1;
        var buf: [16]u8 = undefined;
        const name = std.fmt.bufPrint(&buf, "doc{d}", .{m.n}) catch return;
        _ = m.ui.documentCreate(.{ .name = name, .app = "Sketch" }) catch return;
    }
};
var maker: Maker = .{ .ui = &ui };
try ui.documentsSetTypes("{name Drawing ext skt role editor}");
try ui.documentsSetOpenCommand(.from(&maker, Maker.open));
_ = try ui.documentsOpen("/tmp/a.skt");
```

<!-- tab: Go -->

```go
n := 0
ztk.DocumentsSetTypes("{name Drawing ext skt role editor}")
ztk.DocumentsSetOpenCommand(func(_ ztk.Widget, path string) {
	n++
	ztk.DocumentCreate(fmt.Sprintf("doc%d", n), ztk.DocumentOptions{App: ztk.Ptr("Sketch")})
})
ztk.DocumentsOpen("/tmp/a.skt")
```

<!-- tab: Rust -->

```rust
use ztk::*;

fn main() -> Result<()> {
    // The open command uses the app, so the app must live as long as the
    // program: Box::leak gives it that life.
    let ztk: &'static Ztk = Box::leak(Box::new(Ztk::new(Options::default())?));
    let n = std::cell::Cell::new(0);
    ztk.documents_set_types("{name Drawing ext skt role editor}")?;
    ztk.documents_set_open_command(Box::new(move |_, _path| {
        n.set(n.get() + 1);
        let _ = ztk.document_create(&format!("doc{}", n.get()), DocumentOptions { app: Some("Sketch".into()), ..Default::default() });
    }))?;
    ztk.documents_open("/tmp/a.skt")?;
    ztk.run();
    Ok(())
}
```

<!-- end tabs -->

## See also

- [`ztk::document`](document.md)
- [`ztk::recent`](recent.md)
- [Projects: document types](../projects.md#document-types)
