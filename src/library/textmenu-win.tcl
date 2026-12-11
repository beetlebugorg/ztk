# The context menu of text in the Windows look (ztk#1080): a right click,
# Shift-F10, or the Menu key shows the menu of src/widgets/textmenu.zig. A
# script can change these bindings, as the bindings of the library of Tk.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

foreach c {Entry Spinbox TEntry TSpinbox TCombobox Text} {
    bind $c <Button-3> {::ztk::priv::wintextmenu %W %X %Y}
    bind $c <Shift-Key-F10> {::ztk::priv::wintextmenukey %W}
    bind $c <Key-Menu> {::ztk::priv::wintextmenukey %W}
}
