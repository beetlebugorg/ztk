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

## radiobutton

![A segmented control of PNG, JPEG, and WebP with PNG selected, the radio buttons Draft, Normal, and Best with Best selected, and the line PNG, best quality](../site/shots/widget-radiobutton-light.png)

<!-- widget: radiobutton; shot: update -->
```tcl
wm title . "Export image"
ztk::style add {Label.muted { color: var(--muted); }}
proc show {} { .sum configure -text "$::format, [string tolower $::quality] quality" }
frame .fmt
foreach {w f} {png PNG jpeg JPEG webp WebP} {
    radiobutton .fmt.$w -text $f -variable format -value $f -indicatoron 0 -command show
    ztk::class .fmt.$w add segmented
    pack .fmt.$w -side left
}
pack .fmt -anchor w -padx 16 -pady {16 8}
foreach q {Draft Normal Best} {
    radiobutton .[string tolower $q] -text $q -variable quality -value $q -command show
    pack .[string tolower $q] -anchor w -padx 16
}
label .sum
ztk::class .sum add muted
pack .sum -anchor w -padx 16 -pady 8
set format PNG
set quality Best
show
```

The style class `segmented` joins radio buttons with `-indicatoron 0` into a segmented control.

## In CSS

The indicator is the part `::indicator`, and the states are pseudo-classes:

```css
Checkbutton.switch:checked::indicator { background: #16a34a; }
Radiobutton:hover::indicator { border-color: var(--accent); }
```

The `ttk` forms are on [Themed widgets](ttk.md).
