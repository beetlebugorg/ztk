# Contact sheets

A contact sheet shows each value of one set side by side, so that you choose a value by eye, and a fault shows at one look.

The build of the docs draws each sheet from the list of values in the code of ztk (`tools/sheets.tcl`), so a new value gets its cell with no work by hand. Two cells of one sheet that must differ and have the same pixels fail the build, unless the page has a note for them.

- [Cursors](cursors.md): each shape of `-cursor`, and the names of Tk that give it.
- [Reliefs](reliefs.md): each `-relief` at the border widths 1, 2, and 4.
- [Canvas lines](canvas.md): each cap style, join style, arrow, arc style, dash pattern, and smooth method of the canvas.
