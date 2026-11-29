# Scale and scrollbar

**Live:** the Scale and Scrollbar cards of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery).

## scale

![A Volume scale at 40 with the ticks 0, 25, 50, 75, and 100, the value 40, and a Mute switch that is off](../site/shots/widget-scale-light.png)

<!-- widget: scale; shot: update -->
```tcl
wm title . "Sound"
. configure -padx 16 -pady 16
set vol 40
label .l -text "Volume"
label .v -textvariable vol
scale .vol -orient horizontal -from 0 -to 100 -variable vol -tickinterval 25 -showvalue 0
checkbutton .mute -text "Mute" -variable mute -command {
    .vol configure -state [expr {$mute ? "disabled" : "normal"}]
}
ztk::class .mute add switch
grid .l .v -sticky w
grid .vol - -sticky ew -pady 8
grid .mute - -sticky w
grid configure .v -sticky e
grid columnconfigure . 0 -weight 1
```


- The slider follows the pointer on the render thread, so a drag stays smooth while the script is busy.
- The parts `::trough`, `::fill`, `::slider`, and `::value` accept CSS rules.

## scrollbar

![A share window with a long link in an entry, a horizontal scrollbar under it, and a blue Copy link button](../site/shots/widget-scrollbar-light.png)

<!-- widget: scrollbar; shot: update -->
```tcl
wm title . "Share"
. configure -padx 16 -pady 16
label .l -text "Anyone with the link can view the file."
entry .link -xscrollcommand {.s set}
scrollbar .s -orient horizontal -command {.link xview}
.link insert 0 "https://files.example.com/s/7f3a9c2e/quarterly-report-final-v3.pdf?view=1"
.link xview moveto 0
button .copy -text "Copy link" -command {clipboard clear; clipboard append [.link get]; .copy configure -text Copied}
ztk::class .copy add primary
pack .l -anchor w
pack .link .s -fill x -pady {8 0}
pack .copy -anchor e -pady 8
```

- The modern scrollbar is an overlay. Its thumb shows while the view scrolls, on hover, and during a drag, and then fades out. The `classic` theme draws the scrollbar of Tk.
- A scroll by units or pages eases over 160 ms. A touchpad step adds momentum.
- The mouse wheel sends `<MouseWheel>` with `%D` (120 for one step), and `<Shift-MouseWheel>` for a horizontal step, as in Tk 8.7. A touchpad gives fractions of 120.
- The parts `::trough` and `::thumb` and the pseudo-class `:scrolling` accept CSS rules.
