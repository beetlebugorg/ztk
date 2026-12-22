# Entry and spinbox

**Live:** the Text input card of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery).

## entry

![A sign-in form with the email ada@example.com, an empty password entry with the placeholder 8 characters or more, and a blue Sign in button](../site/shots/widget-entry-light.png)

<!-- widget: entry; shot: update -->
```tcl
wm title . "Sign in"
ztk::style add {Label.muted { color: var(--muted); }}
set email "ada@example.com"
. configure -padx 16 -pady 16
label .le -text Email
entry .email -textvariable email -width 24
label .lp -text Password
entry .pw -show • -width 24 -placeholder "8 characters or more"
button .go -text "Sign in" -command {
    set status "Signed in as $email"
}
ztk::class .go add primary
label .status -textvariable status
ztk::class .status add muted
grid .le .email -sticky w -padx 8 -pady 4
grid .lp .pw -sticky w -padx 8 -pady 4
grid x .go -sticky w -padx 8 -pady 8
grid x .status -sticky w -padx 8
grid configure .le .lp -sticky e
```


- `-placeholder` and `-placeholderforeground` show a hint in an empty entry. They are the names of Tk 8.7. Each theme draws the hint italic and in its muted color, one pixel after the caret, so the hint of a password field looks unlike typed text. The part `::placeholder` reads `color`, `font-style`, and `font-weight`.
- The style class `search` adds a search icon and a clear button.
- Undo and redo: Control-z, Control-Shift-z, and Control-y, or `event generate .email <<Undo>>`. A run of typed text is one step.
- On Linux, an entry has the Emacs keys of Tk: Control-b and Control-f move by a character, Control-h and Control-d delete one, and Control-k deletes to the end. `entry` and `spinbox` also have Control-t and, with the Alt key as Meta, Meta-b, Meta-f, Meta-d, Meta-BackSpace, and Meta-Delete for words. When the app binds one of these keys, for example `bind . <Control-f>`, the entry leaves the key to the app.
- Cut, copy, and paste use the `clipboard` command. The clipboard is the clipboard of the system on Windows, macOS, and Wayland, and local to the app on X11 and the web.
- `xview` and `-xscrollcommand` connect an entry to a [scrollbar](range.md).
- Left, Right, Backspace, and Delete move and delete by grapheme cluster (Unicode UAX #29), and a double click selects a word of UAX #29. The index of an entry still counts characters, as in Tk.

### The entry in Zig, Go, and Rust

The text of an entry is a variable: `ui.variable` in Zig and Rust, `ztk.NewVar` in Go. A change in the entry changes the variable, and a new value of the variable shows in the entry ([the Zig API](../zig-api.md#variables)).

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
set name "Ada"
entry .name -textvariable name -width 20
pack .name
puts $name
```

<!-- tab: Zig -->

```zig
const name = try ui.variable([]const u8, "Ada");
const e = try ztk.Entry.create(&ui, ui.root(), .{ .textvariable = name, .width = 20 });
try e.pack(.{});
std.debug.print("{s}\n", .{try name.get()});
```

<!-- tab: Go -->

```go
name, _ := ztk.Variable("Ada")
e, _ := ztk.NewEntry(ztk.Root(), ztk.EntryOptions{Textvariable: name, Width: ztk.Ptr(20)})
e.Pack(ztk.Pack{})
text, _ := name.Get()
fmt.Println(text)
```

<!-- tab: Rust -->

```rust
let name = ztk.variable(String::from("Ada"))?;
let e = ztk.entry(&ztk.root(), EntryOptions { textvariable: Some(name.clone()), width: Some(20), ..Default::default() })?;
e.w.pack(Pack::default())?;
println!("{}", name.get()?);
```

<!-- end tabs -->

## Validation

Validation follows Tk: the modes, the `%` fields, and `-invalidcommand`.

<!-- live -->
```tcl
wm title . "Order"
ztk::style add {Label.muted { color: var(--muted); }}
. configure -padx 16 -pady 16
label .l -text "Copies"
entry .qty -textvariable qty -width 6 -validate key \
    -validatecommand {string is integer %P} -invalidcommand bell
label .total
ztk::class .total add muted
trace add variable qty write {apply {args {
    .total configure -text [format "%.2f EUR" [expr {[scan 0$::qty %d] * 4.5}]]
}}}
set qty 3
grid .l .qty .total -padx 4
label .hint -text "A letter rings the bell and changes nothing."
ztk::class .hint add muted
grid .hint - - -sticky w -padx 4 -pady 8
```

## spinbox

![A print form with a Copies spinbox at 1, a readonly Paper spinbox at A4, and a blue Print button](../site/shots/widget-spinbox-light.png)

<!-- widget: spinbox; shot: update -->
```tcl
wm title . "Print"
ztk::style add {Label.muted { color: var(--muted); }}
. configure -padx 16 -pady 16
label .lc -text Copies
spinbox .copies -from 1 -to 99 -width 6
label .ls -text Paper
spinbox .paper -values {A3 A4 A5 B5} -state readonly -width 8
button .go -text Print -command {
    set n [.copies get]
    set paper [.paper get]
    .status configure -text "$n × $paper sent to the printer"
}
ztk::class .go add primary
label .status
ztk::class .status add muted
grid .lc .copies -sticky w -padx 8 -pady 4
grid .ls .paper -sticky w -padx 8 -pady 4
grid x .go -sticky w -padx 8 -pady 8
grid x .status -sticky w -padx 8
grid configure .lc .ls -sticky e
```

A spinbox has `-format`, `-wrap`, `-command`, and the repeat of a held button. The buttons are the parts `::buttonup` and `::buttondown` in CSS.

### The spinbox in Zig, Go, and Rust

The text of a spinbox is a variable of a string, as in an entry.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
set count 3
spinbox .count -from 1 -to 5 -textvariable count
pack .count
```

<!-- tab: Zig -->

```zig
const count = try ui.variable([]const u8, "3");
const s = try ztk.Spinbox.create(&ui, ui.root(), .{ .from = 1, .to = 5, .textvariable = count });
try s.pack(.{});
```

<!-- tab: Go -->

```go
count, _ := ztk.Variable("3")
s, _ := ztk.NewSpinbox(ztk.Root(), ztk.SpinboxOptions{From: ztk.Ptr(1.0), To: ztk.Ptr(5.0), Textvariable: count})
s.Pack(ztk.Pack{})
```

<!-- tab: Rust -->

```rust
let count = ztk.variable(String::from("3"))?;
let s = ztk.spinbox(&ztk.root(), SpinboxOptions { from: Some(1.0), to: Some(5.0), textvariable: Some(count.clone()), ..Default::default() })?;
s.w.pack(Pack::default())?;
```

<!-- end tabs -->
