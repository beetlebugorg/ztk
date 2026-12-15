# `ztk::pdfview`

Makes a viewer of the pages of a PDF document of `ztcl::pdf`, with its scrollbars, its zoom, and its keys.

## Synopsis

```tcl
ztk::pdfview PATH ?-option value ...?
PATH page ?N?
PATH pages
PATH scale
PATH built
PATH configure ?-option? ?value -option value ...?
PATH cget -option
PATH yview ?args?
PATH xview ?args?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `PATH` | widget path | | The new widget, a frame with a canvas and two scrollbars. |
| `-document` | document | | A document of `ztcl::pdf open` or `create`. |
| `-zoom` | word or number | `fitwidth` | `fitwidth`: the widest page fills the width. `fitpage`: the tallest page also fits the height. A number: a percent from 10 to 6400. A fit zoom follows each resize. |
| `-gap` | pixels | 10 | The space around and between the pages. |
| `-background` | color | `#808080` | The color around the pages. |
| `-width`, `-height` | pixels | 400, 500 | The size that the canvas asks for. |
| `-pagecommand` | script | | Runs with the number of the current page added, when that page changes. |

The pages go in a column, each one the size of its crop box at the zoom. A page gets its picture (`ztk::draw pdfpage`) only when it comes into view, so a long document costs only the pages that show. A new zoom drops the pictures, and the pages in view build again. The current page is the page at the middle of the view.

Keys of the canvas: Up and Down scroll by a step, Page Up and Page Down by a view, Home and End go to the first and the last page, and Control-plus and Control-minus zoom by 1.25. The wheel scrolls.

## Return value

`ztk::pdfview` gives `PATH`. `page` gives the current page, from 1, or 0 with no document. `page N` goes to page N and gives it. `pages` gives the count of pages, `scale` the pixels of a point, and `built` the pages that have a picture, in order.

## Errors

| Error | When |
|---|---|
| `bad option "-X": must be -document, -zoom, -gap, -background, -width, -height, or -pagecommand` | The option is not one of these. |
| `bad zoom "Z": must be fitwidth, fitpage, or a percent from 10 to 6400` | The zoom is out of range. |
| `bad page "N": must be from 1 to COUNT` | `page` names no page of the document. |
| `can not find document "D"` | `-document` names no document. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes |
| macOS | Yes |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | Yes |
| iOS, Android | Yes |
| Headless | Yes |

## Example

```tcl
package require ztcl::pdf
set d [ztcl::pdf create]
foreach color {{1 0 0} {0 0.5 0}} {
    set p [ztcl::pdf page $d 200 120]
    ztcl::pdf rect $d $p 20 20 160 80 -fill $color
}
ztk::pdfview .v -document $d -zoom 100 -width 240 -height 200
pack .v -fill both -expand 1
update
.v page 2
```

### Open a file

`ztcl::pdf open` reads the bytes of a PDF file. This example reads the bytes that `ztcl::pdf bytes` writes, so it needs no file; a real file needs the capability `file` to read it.

```tcl
package require ztcl::pdf
set made [ztcl::pdf create]
ztcl::pdf rect $made [ztcl::pdf page $made 200 200] 40 40 120 120 -fill {0.15 0.39 0.92}
set d [ztcl::pdf open [ztcl::pdf bytes $made]]
# A file: set f [open manual.pdf rb]; set d [ztcl::pdf open [read $f]]; close $f
ztk::pdfview .v -document $d -zoom fitpage -width 240 -height 240
pack .v -fill both -expand 1
update
puts "[.v pages] page"
```

```text
1 page
```

### The zoom

`-zoom` takes `fitwidth`, `fitpage`, or a percent. `scale` gives the pixels of a point: 1.5 at 150.

```tcl
package require ztcl::pdf
set d [ztcl::pdf create]
ztcl::pdf rect $d [ztcl::pdf page $d 200 100] 10 10 180 80 -fill {0 0.5 0}
ztk::pdfview .v -document $d -zoom 150 -width 320 -height 200
pack .v -fill both -expand 1
update
puts [.v scale]
.v configure -zoom fitwidth
update
puts [expr {[.v scale] > 1.0}]
```

```text
1.5
1
```

### The page and the scroll

`page N` scrolls to a page, and `-pagecommand` follows the page at the middle of the view. `yview` scrolls as a canvas does.

```tcl
package require ztcl::pdf
set d [ztcl::pdf create]
for {set i 0} {$i < 4} {incr i} { ztcl::pdf page $d 200 200 }
ztk::pdfview .v -document $d -zoom 100 -width 240 -height 200 -pagecommand {puts}
pack .v -fill both -expand 1
update
.v page 3
update
.v yview moveto 1.0
update
puts "now [.v page]"
```

```text
1
3
4
now 4
```

## See also

- [`ztk::draw`](draw.md): `ztk::draw pdfpage` draws one page into a picture.
