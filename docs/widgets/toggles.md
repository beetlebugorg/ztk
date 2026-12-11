# Check and radio buttons

**Live:** the check button and radio button cards of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery).

## checkbutton

![A Back up every night switch that is on, and the check button All folders in the mixed state above Documents and Photos, which are on, and Music, which is off](../site/shots/widget-checkbutton-light.png)

<!-- widget: checkbutton; shot: update -->
```tcl
wm title . "Backup"
set nightly 1
checkbutton .nightly -text "Back up every night" -variable nightly
ztk::class .nightly add switch
checkbutton .all -text "All folders" -variable all -tristatevalue some -command {
    foreach f {docs photos music} { set $f $all }
}
pack .nightly .all -anchor w -padx 16 -pady {16 4}
proc count {} {
    set n [expr {$::docs + $::photos + $::music}]
    set ::all [expr {$n == 0 ? 0 : $n == 3 ? 1 : "some"}]
}
foreach {f t} {docs Documents photos Photos music Music} {
    set $f [expr {$f ne "music"}]
    checkbutton .$f -text $t -variable $f -command count
    pack .$f -anchor w -padx {40 16}
}
count
```


- The style class `switch` draws a check button as a switch. Its knob slides with a spring.
- A variable with the value of `-tristatevalue` shows the mixed state.
- `select`, `deselect`, `toggle`, and `invoke` work as in Tk. `flash` has no effect.

### The checkbutton in Zig, Go, and Rust

Its variable is a bool: true while the box is on. `invoke` clicks it, and `command` runs after the change ([the Zig API](../zig-api.md#variables)). The mixed state has its own calls: `value` and `setValue` in Zig, `GetValue` and `SetValue` in Go, `get_value` and `set_value` in Rust, and `ztk_checkbutton_get_value` and `ztk_checkbutton_set_value` in C. Each takes or gives off, on, or mixed. A checkbutton shows mixed with its variable at `-tristatevalue`, and a `ttk::checkbutton` with the state `alternate`.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
set sound 0
checkbutton .sound -text "Sound" -variable sound
pack .sound
.sound invoke
puts $sound
```

<!-- tab: Zig -->

```zig
const sound = try ui.variable(bool, false);
const c = try ztk.Checkbutton.create(&ui, ui.root(), .{ .text = "Sound", .variable = sound });
try c.pack(.{});
try c.widget.invoke();
std.debug.print("{}\n", .{try sound.get()});
```

<!-- tab: Go -->

```go
sound, _ := ztk.Variable(false)
c, _ := ztk.NewCheckbutton(ztk.Root(), ztk.CheckbuttonOptions{Text: ztk.Ptr("Sound"), Variable: sound})
c.Pack(ztk.Pack{})
c.Invoke()
on, _ := sound.Get()
fmt.Println(on)
```

<!-- tab: Rust -->

```rust
let sound = ztk.variable(false)?;
let c = ztk.checkbutton(&ztk.root(), CheckbuttonOptions { text: Some("Sound".into()), variable: Some(sound.clone()), ..Default::default() })?;
c.w.pack(Pack::default())?;
c.w.invoke()?;
println!("{}", sound.get()?);
```

<!-- end tabs -->

## radiobutton

![A segmented control of PNG, JPEG, and WebP with PNG selected, the radio buttons Draft, Normal, and Best with Best selected, and the line PNG · Best](../site/shots/widget-radiobutton-light.png)

<!-- widget: radiobutton; shot: update -->
```tcl
wm title . "Export image"
ztk::style add {Label.muted { color: var(--muted); }}
proc show {} { .sum configure -text "$::format · $::quality" }
frame .fmt
foreach {w f} {png PNG jpeg JPEG webp WebP} {
    radiobutton .fmt.$w -text $f -variable format -value $f -indicatoron 0 -command show
    pack .fmt.$w -side left
}
pack .fmt -anchor w -padx 16 -pady {16 8}
foreach {w q} {draft Draft normal Normal best Best} {
    radiobutton .$w -text $q -variable quality -value $q -command show
    pack .$w -anchor w -padx 16
}
label .sum
ztk::class .sum add muted
pack .sum -anchor w -padx 16 -pady 8
set format PNG
set quality Best
show
```

A row of radio buttons with `-indicatoron 0` is a segmented control, as the example shows. ztk finds the row and gives each of its buttons the style class `segmented`, and the theme draws the buttons as one control. The app makes no `ztk::class` call. A row has these properties:

- It has two or more buttons with the same `-variable` and the same parent.
- The buttons are next to each other in the manager of the parent: in the packing list with `-side left` or `-side right`, or in one row of `grid`, with no other widget between them.
- A `ttk::radiobutton` with `-style Toolbutton` makes a row in the same way.

ztk checks the rows again at the next frame after a change of `-variable`, `-indicatoron`, or `-style`, a `pack` or `grid` command, or a `destroy`. A button that leaves its row loses the class. A radio button in a column, a radio button alone, and a radio button with its indicator keep their own look.

The options, the variable, `-command`, `invoke`, the keys, and the focus are the same as in Tk.

To keep the look of one button, remove the class. ztk does not add it again to that button:

```tcl
ztk::class .fmt.png remove segmented
```

`ztk::class PATH add segmented` gives a button the class when it is not in a row.


### The radiobutton in Zig, Go, and Rust

The buttons of a group share one variable of a string. A click puts the `value` of the button in it ([the Zig API](../zig-api.md#variables)).

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
set size m
radiobutton .s -text "Small" -value s -variable size
radiobutton .m -text "Medium" -value m -variable size
pack .s .m
.s invoke
puts $size
```

<!-- tab: Zig -->

```zig
const size = try ui.variable([]const u8, "m");
const s = try ztk.Radiobutton.create(&ui, ui.root(), .{ .text = "Small", .value = "s", .variable = size });
const m = try ztk.Radiobutton.create(&ui, ui.root(), .{ .text = "Medium", .value = "m", .variable = size });
try s.pack(.{});
try m.pack(.{});
try s.widget.invoke();
std.debug.print("{s}\n", .{try size.get()});
```

<!-- tab: Go -->

```go
size, _ := ztk.Variable("m")
s, _ := ztk.NewRadiobutton(ztk.Root(), ztk.RadiobuttonOptions{Text: ztk.Ptr("Small"), Value: ztk.Ptr("s"), Variable: size})
m, _ := ztk.NewRadiobutton(ztk.Root(), ztk.RadiobuttonOptions{Text: ztk.Ptr("Medium"), Value: ztk.Ptr("m"), Variable: size})
s.Pack(ztk.Pack{})
m.Pack(ztk.Pack{})
s.Invoke()
v, _ := size.Get()
fmt.Println(v)
```

<!-- tab: Rust -->

```rust
let size = ztk.variable(String::from("m"))?;
let s = ztk.radiobutton(&ztk.root(), RadiobuttonOptions { text: Some("Small".into()), value: Some("s".into()), variable: Some(size.clone()), ..Default::default() })?;
let m = ztk.radiobutton(&ztk.root(), RadiobuttonOptions { text: Some("Medium".into()), value: Some("m".into()), variable: Some(size.clone()), ..Default::default() })?;
s.w.pack(Pack::default())?;
m.w.pack(Pack::default())?;
s.w.invoke()?;
println!("{}", size.get()?);
```

<!-- end tabs -->

## ttk::toggleswitch

`ttk::toggleswitch` is the switch of Tk 9.1: a track and a knob, on or off, with an optional text before the track. ztk has it in each release of Tcl.

```tcl
ttk::toggleswitch .wifi -text "Wi-Fi" -variable wifi -command {puts "Wi-Fi $wifi"}
ttk::toggleswitch .small -size 1
pack .wifi .small -anchor w -padx 16 -pady 8
.wifi toggle
```

- `-size` 1, 2, or 3 sets the size of the track. The style follows the size and the text: `Toggleswitch2` for a switch with no text, `ToggleswitchEx2` for one with a `-text` or a `-width`, each after a prefix such as `My.` that the style had. A `-style` of that form sets `-size`.
- `switchstate` gives or sets the state, and `toggle` changes it. Each runs `-command` when the state changed and gives its result. A write of the variable changes the state and runs no command.
- The variable gets `-onvalue` or `-offvalue`. Its default is the path of the widget. While the variable does not exist, the switch has the state `invalid`.
- A click toggles the switch, and so does the space key. A drag moves the knob, and the release turns the switch on or off by the side of the middle that the knob is on.
- `get`, `set`, and `xcoord` give and set the place of the knob, from 0 at the left end to `get max` at the right end.
- In CSS the type is `Toggleswitch`, with the style class `switch`. The rules of `Checkbutton.switch` apply to it too.

### The toggleswitch in Zig, Go, and Rust

The variable holds a text: `-onvalue` or `-offvalue`. `toggleswitchToggle` changes the state, and `toggleswitchSetState` and `toggleswitchGetState` set and give it ([the Zig API](../zig-api.md#variables)).

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
set wifi 0
ttk::toggleswitch .wifi -text "Wi-Fi" -variable wifi
pack .wifi
.wifi toggle
puts $wifi
```

<!-- tab: Zig -->

```zig
const wifi = try ui.variable([]const u8, "0");
const s = try ztk.Toggleswitch.create(&ui, ui.root(), .{ .text = "Wi-Fi", .variable = wifi });
try s.pack(.{});
_ = try s.widget.toggleswitchToggle();
std.debug.print("{s}\n", .{try wifi.get()});
```

<!-- tab: Go -->

```go
wifi, _ := ztk.Variable("0")
s, _ := ztk.NewToggleswitch(ztk.Root(), ztk.ToggleswitchOptions{Text: ztk.Ptr("Wi-Fi"), Variable: wifi})
s.Pack(ztk.Pack{})
s.ToggleswitchToggle()
on, _ := wifi.Get()
fmt.Println(on)
```

<!-- tab: Rust -->

```rust
let wifi = ztk.variable(String::from("0"))?;
let s = ztk.toggleswitch(&ztk.root(), ToggleswitchOptions { text: Some("Wi-Fi".into()), variable: Some(wifi.clone()), ..Default::default() })?;
s.w.pack(Pack::default())?;
s.w.toggleswitch_toggle()?;
println!("{}", wifi.get()?);
```

<!-- end tabs -->

## In CSS

The indicator is the part `::indicator`, and the states are pseudo-classes:

```css
Checkbutton.switch:checked::indicator { background: #16a34a; }
Radiobutton:hover::indicator { border-color: var(--accent); }
```

The `ttk` forms are on [Themed widgets](ttk.md).
