# The context menu of text in the macOS look (ztk#1075): a right click or
# a Control-click shows the menu of src/widgets/textmenu.zig. A script can
# change these bindings, as the bindings of the library of Tk.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

foreach c {Entry Spinbox TEntry TSpinbox TCombobox Text} {
    bind $c <Button-3> {::ztk::priv::textmenu %W %x %y %X %Y}
    bind $c <Control-Button-1> {::ztk::priv::textmenu %W %x %y %X %Y}
}
