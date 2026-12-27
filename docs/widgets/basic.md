# Frames, labels, and buttons

**Live:** the Buttons card and the Labelframe card of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery), and the [sign-in form](https://beetlebug.org/ztk/play/index.html?example=signin).

## frame, label, and button

![A print queue window with the file bracket-v2.gcode, the line Ready, 42 minutes, PLA, a blue Start print button, and a disabled Stop button](../site/shots/widget-button-light.png)

<!-- widget: button; shot: update -->
```tcl
wm title . "Print queue"
ztk::style add {Label.muted { color: var(--muted); }}
label .file -text "bracket-v2.gcode" -font {TkDefaultFont 13 bold}
label .info -text "Ready · 42 minutes · PLA"
ztk::class .info add muted
frame .bar
button .bar.start -text "Start print" -command {
    .bar.start configure -state disabled
    .bar.stop configure -state normal
    .info configure -text "Printing layer 1 of 180"
}
button .bar.stop -text "Stop" -state disabled -command {
    .bar.stop configure -state disabled
    .bar.start configure -state normal
    .info configure -text "Stopped · the bed cools down"
}
ztk::class .bar.start add primary
pack .file -anchor w -padx 16 -pady {16 0}
pack .info -anchor w -padx 16
pack .bar -anchor w -padx 12 -pady 12
pack .bar.start .bar.stop -side left -padx 4
```


The references of [button](../reference/button.tcl) and [label](../reference/label.tcl) have each option and each widget command of the widget, with examples.

The same button with a command in the other languages of ztk ([the Zig API](../zig-api.md)). The command of Zig is a function and its state; Go and Rust take a closure.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
set count 0
button .go -text "Start print" -command { incr count }
pack .go
```

<!-- tab: Zig -->

```zig
const Job = struct {
    count: u32 = 0,
    fn start(job: *Job, _: ztk.Press) void {
        job.count += 1;
    }
};
var job: Job = .{};
const go = try ztk.Button.create(&ui, ui.root(), .{
    .text = "Start print",
    .command = .from(&job, Job.start),
});
try go.pack(.{});
```

<!-- tab: Go -->

```go
count := 0
b, _ := ztk.NewButton(ztk.Root(), ztk.ButtonOptions{
	Text:    ztk.Ptr("Start print"),
	Command: func(ztk.Widget) { count++ },
})
b.Pack(ztk.Pack{})
```

<!-- tab: Rust -->

```rust
let count = std::rc::Rc::new(std::cell::Cell::new(0));
let c = count.clone();
let b = ztk.button(&ztk.root(), ButtonOptions {
    text: Some("Start print".into()),
    command: Some(Box::new(move |_| c.set(c.get() + 1))),
    ..Default::default()
})?;
b.w.pack(Pack::default())?;
```

<!-- end tabs -->

<!-- more: The details of button -->

- `button` has `invoke`, `flash`, `-command`, `-state`, and `-default`. A button is a `Button` in CSS.
- The theme gives the border and the padding, so `-borderwidth`, `-padx`, and `-pady` default to 0. A value of the script overrides the theme.
- `ztk::class .bar.start add primary` gives a widget a style class for your stylesheet.

<!-- end more -->

### Turned text

`-textangle` of `label` and `ttk::label`, an option of Tk 9.1 that ztk has in each release, turns the text counterclockwise by a count of degrees about its center. The requested size grows to hold the turned text, so a label at 90 degrees is tall and narrow. A label with an image does not turn.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
label .side -text "Queue" -textangle 90
pack .side -side left -fill y
```

<!-- tab: Zig -->

```zig
const side = try ztk.Label.create(&ui, ui.root(), .{ .text = "Queue", .textangle = 90 });
try side.pack(.{ .side = .left, .fill = .y });
```

<!-- tab: Go -->

```go
side, _ := ztk.NewLabel(ztk.Root(), ztk.LabelOptions{Text: ztk.Ptr("Queue"), Textangle: ztk.Ptr(90.0)})
side.Pack(ztk.Pack{Side: ztk.SideLeft, Fill: ztk.FillY})
```

<!-- tab: Rust -->

```rust
let side = ztk.label(&ztk.root(), LabelOptions { text: Some("Queue".into()), textangle: Some(90.0), ..Default::default() })?;
side.w.pack(Pack { side: Some(Side::Left), fill: Some(Fill::Y), ..Default::default() })?;
```

<!-- end tabs -->

### Spans of the text

`-spans` of `label` and `ttk::label`, an option of ztk, marks parts of the text, as the matched letters of a search. The value has groups of three words: a start index, an end index, and the name of a CSS part. The characters from the start up to the end, counted from 0 across the lines, take the `color`, the `background`, and the `text-decoration` of that part of the label. A font in the rule has no effect, so the label keeps its size.

```tcl
ztk::style add {
  Label::hit { color: #b91c1c; background: #fef08a }
}
label .result -text "Open recent file"
.result configure -spans {5 11 hit}
```

A rule for a class, as `.results::hit`, gives the spans of the labels of that class their own look.

The indexes are code points, as for `-underline`, and follow a wrap of `-wraplength`. The spans stay when the text changes, so a script sets them again with the text. An empty or reversed span draws nothing, and a span past the end of the text stops at its end or at the ellipsis. A label draws its first 64 spans. A part with no rule draws as the rest of the text. A disabled label keeps the colors of its spans; a rule as `Label::hit:disabled` changes them.

## labelframe and message

![A labelframe with the title Before you print around a tip of three lines, and a Got it button](../site/shots/widget-labelframe-light.png)

<!-- widget: labelframe; shot: update -->
```tcl
wm title . "Printer tips"
labelframe .tip -text "Before you print" -padx 12 -pady 8
message .tip.m -width 280 -text "Clean the bed, and check that the filament turns freely."
button .ok -text "Got it" -command {.tip configure -text "Tip read"}
pack .tip.m -anchor w
pack .tip -fill x -padx 16 -pady {16 8}
pack .ok -anchor e -padx 16
```

## toplevel and grab

```tcl
toplevel .about -padx 24 -pady 16
wm title .about "About Sketch"
label .about.name -text "Sketch 1.2" -font {TkDefaultFont 14 bold}
label .about.note -text "A small drawing app made with ztk."
button .about.ok -text "Close" -command {destroy .about}
pack .about.name .about.note -pady 4
pack .about.ok -pady {12 0}
grab .about
```

Each `toplevel` has its own window and render thread. `grab` is local: `-global` acts as a local grab. In the browser, only the window `.` has a canvas.

## Tooltips

`ztk::tooltip path ?text?` shows a text when the pointer rests on a widget. The tooltip fades in and out, and its part `::tooltip` accepts CSS rules.

![An editor toolbar with the buttons Save, Share, and Print, and a hint to rest the pointer on a button](../site/shots/widget-tooltip-light.png)

<!-- widget: tooltip; shot: update -->
```tcl
wm title . "Editor"
ztk::style add {Label.muted { color: var(--muted); }}
frame .tools
foreach {name text tip done} {
    save Save "Save the document (Ctrl+S)" "Saved"
    share Share "Copy a link to the document" "Link copied"
    print Print "Print on the default printer" "Sent to the printer"
} {
    button .tools.$name -text $text -command [list set status $done]
    ztk::tooltip .tools.$name $tip
    pack .tools.$name -side left -padx 4
}
set status "Point at a button to see its tip."
label .status -textvariable status
ztk::class .status add muted
pack .tools -anchor w -padx 12 -pady 12
pack .status -anchor w -padx 16
```
