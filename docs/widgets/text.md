# Text

**Live:** the [playground](https://beetlebug.org/ztk/play/index.html) runs the example below.

## text

![A text widget with the heading ztk 1.2, a line with a selected blue link, and a list of three steps](../site/shots/widget-text-light.png)

<!-- widget: text; shot: update -->
```tcl
wm title . "Release notes"
text .t -font TkDefaultFont -wrap word -undo 1 -padx 12 -pady 8 -yscrollcommand {.sb set}
scrollbar .sb -command {.t yview}
.t tag configure title -font {TkDefaultFont 14 bold} -spacing3 6
.t tag configure link -foreground #3b82f6 -underline 1
.t tag configure step -lmargin1 4 -lmargin2 22 -spacing1 2
.t insert end "ztk 1.2" title "\n" title
.t insert end "Text is faster now." {} " " {} "Read more" link "\n\n"
foreach line {"Type here." "Control-z undoes a change." "A double click selects a word."} {
    .t insert end "• " step $line step "\n" step
}
.t tag bind link <Enter> {.t configure -cursor hand2}
.t tag bind link <Leave> {.t configure -cursor xterm}
.t tag add sel link.first link.last
pack .sb -side right -fill y -pady 8
pack .t -side left -fill both -expand 1 -padx {8 0} -pady 8
focus .t
```

<!-- more: The details of text -->

- The text widget has the options, the indexes, and the subcommands of Tk 8.6: `bbox`, `compare`, `count`, `delete`, `dlineinfo`, `dump`, `edit`, `get`, `image`, `index`, `insert`, `mark`, `replace`, `search`, `see`, `tag`, `window`, `xview`, and `yview`. `peer` has no peers in ztk. An index has the forms and the modifiers of `text.n`, such as `insert wordend`, `end - 1 chars`, and `insert + 1 display lines`. The unit `graphemes` (or a prefix such as `g`) is a ztk addition: `insert + 1 graphemes` counts grapheme clusters, so an accent, a flag, or an emoji with a skin tone is one step.
- Left, Right, Backspace, and Delete move and delete by grapheme cluster (Unicode UAX #29). A double click selects a word of UAX #29, such as `can't` or `3.14`. A wrapped line breaks only between clusters.
- Tags give text colors, fonts, underlines, margins, spacing, justification, and elided text. `tag bind` runs a script for the events of the tagged text, with `<Enter>` and `<Leave>` as the pointer moves between tags.
- `window create` puts a widget in the text, and `image create` puts a photo image in it. Each one has one place in the index space and moves with the text. `-align`, `-padx`, `-pady`, and `-stretch` place it in its line, and `-create` makes a window when the embed has none. `dump -window` and `dump -image` list them. A delete of the range of a window deletes the window.
- `search` finds exact text or a regular expression, forwards or backwards, with `-all`, `-count`, and `-nocase`. `dump` lists the text, the marks, and the tag edges of a range.
- Marks keep a place in the text with their gravity. `insert` is the caret and `current` is the character under the pointer.
- `-wrap char`, `word`, and `none` wrap the lines, and tabs go to the stops of `-tabs`. A buffer of 1 MB scrolls at the full frame rate: the widget lays out only the lines in the window.
- Right-to-left text follows the bidirectional algorithm of Unicode (UAX #9): Hebrew and Arabic go from right to left, a paragraph whose first strong letter runs from right to left goes to the right edge, and Left and Right move in the order of the screen. `-direction` is a ztk option: with `auto` (the default) each paragraph gets the direction of its first strong letter, and `ltr` and `rtl` set it. A bare `configure` does not list it, as Tk has no such option.
- `-undo 1` turns on undo and redo, with `edit undo`, `edit redo`, `edit separator`, and Control-z. `<<Modified>>` comes when the text changes.
- The keys and the pointer edit the text as in `wish`. Control-Left and Control-Right go by words, Control-Up and Control-Down by paragraphs, and Prior and Next by a page with the cursor at its place in the window. On Linux, the text has the Emacs keys of Tk, such as Control-k and Meta-b. When the app binds one of these keys, for example `bind . <Control-f>`, the text leaves the key to the app. A scroll eases, and a touchpad scrolls by pixels with momentum. The caret blinks while the widget has the focus. Text from an input method shows at the caret until it is committed.
- The part `::selection` gives the colors of the tag `sel` in the modern theme.

<!-- end more -->

### The text in Zig, Go, and Rust

An index is an index of Tk, as in Tcl: "1.0" is the first character and "end" the end. `content` gives the whole text with no newline at the end, and `setContent` replaces it. The getter of the text is `range`, because `get` reads an option.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
text .notes -wrap word -width 40 -height 5
pack .notes
.notes insert end "first line\nsecond"
puts [.notes get 1.0 end-1c]
```

<!-- tab: Zig -->

```zig
const x = try ztk.Text.create(&ui, ui.root(), .{ .wrap = .word, .width = 40, .height = 5 });
try x.pack(.{});
try x.insert("end", "first line\nsecond");
std.debug.print("{s}\n", .{try x.content()});
```

<!-- tab: Go -->

```go
x, _ := ztk.NewText(ztk.Root(), ztk.TextOptions{Wrap: ztk.WrapWord, Width: ztk.Ptr(40), Height: ztk.Ptr(5)})
x.Pack(ztk.Pack{})
x.Insert("end", "first line\nsecond")
s, _ := x.Content()
fmt.Println(s)
```

<!-- tab: Rust -->

```rust
let x = ztk.text(&ztk.root(), TextOptions { wrap: Some(Wrap::Word), width: Some(40), height: Some(5), ..Default::default() })?;
x.w.pack(Pack::default())?;
x.insert("end", "first line\nsecond")?;
println!("{}", x.content()?);
```

<!-- end tabs -->
