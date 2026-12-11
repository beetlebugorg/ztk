# The settings of tools/refdoc.tcl for ztk. Each other .tcl file of this
# folder is one entry of the widget reference. The format is the format
# of ztcl: docs/dev/reference-format.md in the ztcl repository, with the
# same copy of tools/refdoc.tcl.

setting product ztk
setting site https://beetlebug.org/ztk/
setting repo https://github.com/beetlebugorg/ztk
# The folder of the pages of the entries, from the root of the site.
setting prefix reference/
# The first link of the breadcrumb.
setting index reference/
setting index_label {Command reference}
# The areas of the index and of the rail, in order (refAreas of
# docs/site/fm/ztk.tcl has the title of each).
setting areas {windows widgets ttk geometry canvas text images events styles dialogs system ztk}
# The checks run each example with `ztk --headless`, as on X11, so the
# examples give the results of CI also on Windows and macOS, and `exit`
# ends the event loop after the examples. The virtual clock fires each
# timer at once, so each run gives the same times.
setting flags {--headless --windowingsystem x11 --clock virtual}
setting epilog exit

# The examples run once for each release of Tcl and Tk, with these flags
# of ztk. An example or an entry with `tcl` runs only in that release.
release 9.1 {--tcl 9.1}
release 8.6 {--tcl 8.6}
