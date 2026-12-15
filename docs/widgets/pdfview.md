# PDF view

## `ztk::pdfview`

`ztk::pdfview` shows the pages of a PDF document of `ztcl::pdf` in a column, with scrollbars, a zoom, and keys. This one makes a document of three pages: click it, and press Page Down, End, or Control-minus.

![A PDF view on a gray background with a page that has a blue band over three gray lines, most of the next page with an orange band below it, and a scrollbar at the right](../site/shots/widget-pdfview-light.png)

<!-- widget: pdfview; title: PDF view; shot: update; .v page 1; update -->
```tcl
package require ztcl::pdf
wm title . "PDF view"
set d [ztcl::pdf create]
foreach color {{0.15 0.39 0.92} {0.96 0.62 0.04} {0.06 0.73 0.51}} {
    set p [ztcl::pdf page $d 300 200]
    ztcl::pdf rect $d $p 20 140 260 40 -fill $color
    ztcl::pdf rect $d $p 20 108 180 12 -fill {0.6 0.6 0.6}
    ztcl::pdf rect $d $p 20 84 220 12 -fill {0.6 0.6 0.6}
    ztcl::pdf rect $d $p 20 60 140 12 -fill {0.6 0.6 0.6}
}
ztk::pdfview .v -document $d -zoom 60 -width 320 -height 260
pack .v -fill both -expand 1
focus .v
```

| Option or command | What it does |
|---|---|
| `-document doc` | The document of `ztcl::pdf open` or `ztcl::pdf create`. |
| `-zoom z` | `fitwidth` (the default), `fitpage`, or a percent from 10 to 6400. A fit zoom follows each resize. |
| `-pagecommand script` | Runs with the number of the current page added, when that page changes. |
| `-gap`, `-background` | The space around the pages, and its color. |
| `-width`, `-height` | The size that the view asks for. |
| `page ?n?` | Gives the current page, the page at the middle of the view, or goes to page `n`. |
| `pages`, `scale` | The count of pages, and the pixels of a point at the zoom. |
| `yview`, `xview` | Scroll, as a canvas does. |

Keys: Up and Down scroll by a step, Page Up and Page Down by a view, Home and End go to the first and the last page, and Control-plus and Control-minus zoom by 1.25. The wheel scrolls.

### A page number and a zoom

`-pagecommand` keeps a label up to date, and the buttons set the page and the zoom.

<!-- live -->
```tcl
package require ztcl::pdf
wm title . "Pages"
set d [ztcl::pdf create]
for {set i 1} {$i <= 5} {incr i} {
    set p [ztcl::pdf page $d 200 260]
    ztcl::pdf rect $d $p 20 20 160 [expr {40 * $i}] -fill {0.15 0.39 0.92}
}
frame .bar
button .bar.prev -text "Previous" -command {.v page [expr {max(1, [.v page] - 1)}]}
button .bar.next -text "Next" -command {.v page [expr {min([.v pages], [.v page] + 1)}]}
label .bar.n -width 12
button .bar.fit -text "Fit page" -command {.v configure -zoom fitpage}
pack .bar.prev .bar.next .bar.n .bar.fit -side left -padx 2
ztk::pdfview .v -document $d -width 260 -height 220 \
    -pagecommand {apply {{n} {.bar.n configure -text "Page $n of [.v pages]"}}}
pack .bar -fill x -pady 4
pack .v -fill both -expand 1
```

<!-- more: A file -->

`ztcl::pdf open` reads the bytes of a file. The reading needs the capability `file`, which a page of the site does not have.

```tcl
package require ztcl::pdf
set f [open manual.pdf rb]
set d [ztcl::pdf open [read $f]]
close $f
ztk::pdfview .v -document $d -zoom fitwidth
pack .v -fill both -expand 1
```

`examples/pdfview.tcl` is a viewer: a file name, a page number, the page count, previous and next, the zoom, and the keys. With no file it shows a sample document.

<!-- end more -->

<!-- more: Platforms -->

`ztk::pdfview` draws each page with `ztk::draw pdfpage`, so it works on each platform of ztk, the web and the headless backend too. Tk has no PDF widget. The [command page](../commands/pdfview.md) has each option, the errors, and more examples.

<!-- end more -->
